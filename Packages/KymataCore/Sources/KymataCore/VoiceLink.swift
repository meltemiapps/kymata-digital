// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum LinkEvent: Sendable, Equatable {
    case linked(String)
    case failed(LinkError)
    case receiving(call: String, sourceID: Int?, target: String)
    case audio([Int16])
    case receiveEnded
}

/// A live voice connection. PCM is 8 kHz mono in 160 sample (20 ms) frames throughout.
public protocol VoiceLink: Sendable {
    var events: AsyncStream<LinkEvent> { get }
    func connect() async
    func disconnect() async
    func beginTransmit() async
    func send(_ pcm: [Int16]) async
    func endTransmit() async
}

/// Echoes transmissions back. Used for practice without a network, and by the UI tests.
public actor LoopbackLink: VoiceLink {
    public nonisolated let events: AsyncStream<LinkEvent>
    private let sink: AsyncStream<LinkEvent>.Continuation
    private var held: [[Int16]] = []
    public init() { (events, sink) = AsyncStream.makeStream() }
    public func connect() { sink.yield(.linked("ECHO")) }
    public func disconnect() { sink.finish() }
    public func beginTransmit() { held = [] }
    public func send(_ pcm: [Int16]) { held.append(pcm) }
    public func endTransmit() {
        sink.yield(.receiving(call: "ECHO", sourceID: nil, target: "ECHO"))
        held.forEach { sink.yield(.audio($0)) }
        held = []
        sink.yield(.receiveEnded)
    }
}

// MARK: - M17

/// M17 voice over the internet through an mrefd-compatible reflector.
public actor M17Link: VoiceLink {
    public nonisolated let events: AsyncStream<LinkEvent>
    private let sink: AsyncStream<LinkEvent>.Continuation
    private let reflector: M17Reflector, callsign: String, listenOnly: Bool
    private var socket: UDPLink?
    private var tasks: [Task<Void, Never>] = []
    private var linked = false, lastPacket = ContinuousClock.now
    private var rxStream: UInt16?, rxLast = ContinuousClock.now, decoder: Codec2Codec?
    private var txStream: UInt16 = 0, txFrame: UInt16 = 0, txHeld: [UInt8] = [], encoder: Codec2Codec?

    /// `callsign` is nil for receive-only operators, who join with an anonymous listener name.
    public init(reflector: M17Reflector, callsign: String?, listenerTag: String = String(UInt32.random(in: 100...999))) {
        self.reflector = reflector
        listenOnly = callsign == nil
        self.callsign = callsign ?? "LSTN\(listenerTag)"
        (events, sink) = AsyncStream.makeStream()
    }

    public func connect() {
        guard let module = reflector.module.uppercased().first, module.isASCII, module.isLetter,
              let hello = M17.control(listenOnly ? "LSTN" : "CONN", callsign: callsign, module: module),
              let socket = try? UDPLink(host: reflector.host, port: reflector.port) else { return fail(.badAddress) }
        self.socket = socket
        tasks.append(Task { for await p in socket.packets { self.receive(p) } ; self.socketEnded() })
        tasks.append(Task {
            for _ in 0..<5 where !self.linked {
                socket.send(hello)
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            if !self.linked { return self.fail(.timedOut) }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self.housekeeping()
            }
        })
    }

    private func housekeeping() {
        if rxStream != nil, ContinuousClock.now - rxLast > .seconds(1) { endReceive() }
        if linked, ContinuousClock.now - lastPacket > .seconds(30) { fail(.timedOut) }
    }
    private func socketEnded() { if socket != nil { fail(.unreachable) } }
    private func fail(_ e: LinkError) { sink.yield(.failed(e)); disconnect() }

    public func disconnect() {
        if linked, let bye = M17.control("DISC", callsign: callsign) { socket?.send(bye) }
        linked = false
        let s = socket; socket = nil
        s?.close()
        tasks.forEach { $0.cancel() }; tasks = []
        sink.finish()
    }

    private func receive(_ d: [UInt8]) {
        lastPacket = .now
        if d.starts(with: "ACKN") {
            if !linked { linked = true; sink.yield(.linked("\(reflector.name) \(reflector.module.uppercased())")) }
        } else if d.starts(with: "NACK") { fail(.refused)
        } else if d.starts(with: "DISC") { linked = false; fail(.closed)
        } else if d.starts(with: "PING"), let pong = M17.control("PONG", callsign: callsign) { socket?.send(pong)
        } else if let p = M17.StreamPacket(d), p.isPlayableVoice, p.streamID != txStream || txStream == 0 {
            if rxStream != p.streamID {
                if rxStream != nil { endReceive() }
                rxStream = p.streamID; decoder = Codec2Codec()
                sink.yield(.receiving(call: p.source, sourceID: nil, target: "\(reflector.name) \(reflector.module.uppercased())"))
            }
            rxLast = .now
            if let decoder {
                sink.yield(.audio(decoder.decode(Array(p.payload[0..<8]))))
                sink.yield(.audio(decoder.decode(Array(p.payload[8..<16]))))
            }
            if p.isLast { endReceive() }
        }
    }
    private func endReceive() { rxStream = nil; decoder = nil; sink.yield(.receiveEnded) }

    public func beginTransmit() {
        guard linked, !listenOnly else { return }
        encoder = Codec2Codec(); txStream = .random(in: 1...UInt16.max); txFrame = 0; txHeld = []
    }
    public func send(_ pcm: [Int16]) {
        guard let encoder else { return }
        txHeld += encoder.encode(pcm)
        if txHeld.count == 16 { flush(last: false) }
    }
    public func endTransmit() {
        guard let encoder else { return }
        let silence = [Int16](repeating: 0, count: Codec2Codec.samples)
        while txHeld.count < 16 { txHeld += encoder.encode(silence) }
        flush(last: true)
        self.encoder = nil
    }
    private func flush(last: Bool) {
        let p = M17.StreamPacket(streamID: txStream, destination: "@ALL", source: callsign,
                                 frameNumber: txFrame, isLast: last, payload: txHeld)
        if let bytes = p.encoded() { socket?.send(bytes) }
        txFrame = (txFrame + 1) & 0x7FFF; txHeld = []
    }
}
