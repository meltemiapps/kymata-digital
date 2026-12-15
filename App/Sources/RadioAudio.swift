// SPDX-License-Identifier: GPL-3.0-or-later
@preconcurrency import AVFoundation
import KymataCore
import Synchronization

enum Tone: Sendable {
    case link, go, over, warning
    /// Frequency and length of each beep.
    var notes: [(Double, Double)] {
        switch self {
        case .link: [(660, 0.07)]
        case .go: [(880, 0.06), (1320, 0.08)]
        case .over: [(1050, 0.07), (790, 0.09)]
        case .warning: [(420, 0.18), (0, 0.06), (420, 0.18), (0, 0.06), (420, 0.18)]
        }
    }
    func samples() -> [Int16] {
        notes.flatMap { frequency, length -> [Int16] in
            let n = Int(length * 8000)
            return (0..<n).map { i in
                let ramp = min(1, Double(min(i, n - i)) / 60)   // soft edges, no clicks
                return Int16(5200 * ramp * sin(2 * .pi * frequency * Double(i) / 8000))
            }
        }
    }
}

/// Sound in and out as 8 kHz mono PCM. The microphone is only open between `prepareCapture` and `endCapture`.
protocol AudioIO: Sendable {
    func requestMicrophone() async -> Bool
    func start()
    func stop()
    func play(_ pcm: [Int16])
    func beginReceive()
    func tone(_ tone: Tone)
    func prepareCapture()
    func capture() -> AsyncStream<[Int16]>
    func endCapture()
}

/// All engine state is confined to `queue`.
final class RadioAudio: AudioIO, @unchecked Sendable {
    private let queue = DispatchQueue(label: "uk.co.meltemiapps.kymatadigital.audio", qos: .userInteractive)
    private let engine = AVAudioEngine(), player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1)!
    private var running = false, capturing = false
    private var sink: AsyncStream<[Int16]>.Continuation?

    init() {
        engine.attach(player)
        let center = NotificationCenter.default
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            queue.async { if self.running { self.restart() } }
        }
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] n in
            let ended = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue
            guard let self, ended else { return }
            queue.async { if self.running { self.restart() } }
        }
    }

    func requestMicrophone() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    func start() { queue.async { self.running = true; self.restart() } }
    func stop() {
        queue.async {
            self.running = false; self.capturing = false
            self.closeMicrophone()
            self.player.stop(); self.engine.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func restart() {
        engine.removeInputTap()
        player.stop(); engine.stop()
        let session = AVAudioSession.sharedInstance()
        do {
            if capturing {
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            } else {
                try session.setCategory(.playback, mode: .default)
            }
            try session.setActive(true)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            if capturing { installTap() }
            engine.prepare()
            try engine.start()
            player.play()
        } catch {
            capturing = false
            sink?.finish(); sink = nil
        }
    }

    private func installTap() {
        let input = engine.inputNode, native = input.outputFormat(forBus: 0)
        guard native.sampleRate > 0, native.channelCount > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 8000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: native, to: target) else { return }
        var held: [Int16] = []
        input.installTap(onBus: 0, bufferSize: 1024, format: native) { [weak self] buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 8000 / native.sampleRate) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            nonisolated(unsafe) var given = false
            nonisolated(unsafe) let source = buffer
            converter.convert(to: out, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : source
            }
            guard let data = out.int16ChannelData else { return }
            held += UnsafeBufferPointer(start: data[0], count: Int(out.frameLength))
            var frames: [[Int16]] = []
            while held.count >= 160 { frames.append(Array(held.prefix(160))); held.removeFirst(160) }
            let ready = frames
            guard let self else { return }
            queue.async { for f in ready { self.sink?.yield(f) } }
        }
    }

    func prepareCapture() { queue.async { self.capturing = true; self.running = true; self.restart() } }
    func capture() -> AsyncStream<[Int16]> {
        let (stream, continuation) = AsyncStream<[Int16]>.makeStream(bufferingPolicy: .bufferingNewest(100))
        queue.async { self.sink = continuation }
        return stream
    }
    private func closeMicrophone() { engine.removeInputTap(); sink?.finish(); sink = nil }
    func endCapture() {
        queue.async {
            guard self.capturing else { return }
            self.capturing = false
            self.closeMicrophone()
            if self.running { self.restart() }
        }
    }

    private func schedule(_ pcm: [Int16]) {
        guard running, engine.isRunning, !pcm.isEmpty,
              let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count)), let data = b.floatChannelData else { return }
        b.frameLength = AVAudioFrameCount(pcm.count)
        for (i, s) in pcm.enumerated() { data[0][i] = Float(s) / 32768 }
        player.scheduleBuffer(b, completionHandler: nil)
    }
    func play(_ pcm: [Int16]) { queue.async { self.schedule(pcm) } }
    /// 120 ms of silence first, so late packets do not break up speech.
    func beginReceive() { queue.async { self.schedule([Int16](repeating: 0, count: 960)) } }
    func tone(_ tone: Tone) { queue.async { self.schedule(tone.samples()) } }
}

private extension AVAudioEngine {
    /// Touching `inputNode` without permission can raise a prompt, so only do it when a tap could exist.
    func removeInputTap() {
        if AVAudioApplication.shared.recordPermission == .granted { inputNode.removeTap(onBus: 0) }
    }
}

/// Stands in for the sound hardware in UI tests.
final class SilentAudio: AudioIO {
    func requestMicrophone() async -> Bool { true }
    func start() {}
    func stop() {}
    func play(_ pcm: [Int16]) {}
    func beginReceive() {}
    func tone(_ tone: Tone) {}
    func prepareCapture() {}
    private let source = TaskBox()
    func capture() -> AsyncStream<[Int16]> {
        AsyncStream { c in
            source.set(Task {
                var n = 0
                while !Task.isCancelled {
                    let frame = (0..<160).map { i in Int16(6000 * sin(Double(n * 160 + i) * 0.3) * abs(sin(Double(n) * 0.2))) }
                    c.yield(frame); n += 1
                    try? await Task.sleep(for: .milliseconds(20))
                }
                c.finish()
            })
        }
    }
    func endCapture() { source.set(nil) }
}

final class TaskBox: Sendable {
    private let task = Mutex<Task<Void, Never>?>(nil)
    func set(_ t: Task<Void, Never>?) { task.withLock { $0?.cancel(); $0 = t } }
}
