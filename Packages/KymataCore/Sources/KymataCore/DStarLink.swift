// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// DExtra packets, the open reflector protocol of XRF and XLX reflectors.
public enum DExtra {
    static func pad(_ s: String, _ n: Int) -> [UInt8] {
        Array(String(s.uppercased().prefix(n)).padding(toLength: n, withPad: " ", startingAt: 0).utf8)
    }
    static func connect(callsign: String, module: UInt8) -> [UInt8] { pad(callsign, 8) + [0x44, module, 0] }
    static func disconnect(callsign: String) -> [UInt8] { pad(callsign, 8) + [0x44, 0x20, 0] }
    static func keepAlive(callsign: String) -> [UInt8] { pad(callsign, 8) + [0] }

    /// CRC-CCITT, reflected, inverted, low byte first.
    static func crc(_ d: [UInt8]) -> [UInt8] {
        let c = ~d.reduce(UInt16(0xFFFF)) { crc, b in
            (0..<8).reduce(crc ^ UInt16(b)) { c, _ in c & 1 == 1 ? c >> 1 ^ 0x8408 : c >> 1 }
        }
        return [UInt8(c & 0xFF), UInt8(c >> 8)]
    }
    static func prefix(_ kind: UInt8, _ stream: UInt16) -> [UInt8] {
        var d = Array("DSVT".utf8) + [kind, 0, 0, 0, 0x20, 0, 1, 2]
        d.append16(stream); return d
    }
    static func header(stream: UInt16, reflector: String, module: UInt8, callsign: String) -> [UInt8] {
        let body = [0, 0, 0] + pad(reflector, 7) + [module] + pad(callsign, 7) + [0x44]
            + pad("CQCQCQ", 8) + pad(callsign, 8) + pad("KYMT", 4)
        return prefix(0x10, stream) + [0x80] + body + crc(body)
    }
    static let endFrame: [UInt8] = [0x55, 0xC8, 0x7A, 0, 0, 0, 0, 0, 0, 0x25, 0x1A, 0xC6]
    static func frame(stream: UInt16, sequence: UInt8, ambe: [UInt8]) -> [UInt8] {
        // Sequence 0 realigns receivers with the sync pattern. The others carry empty slow data.
        prefix(0x20, stream) + [sequence] + ambe + (sequence == 0 ? [0x55, 0x2D, 0x16] : [0x16, 0x29, 0xF5])
    }
    static func end(stream: UInt16, sequence: UInt8) -> [UInt8] { prefix(0x20, stream) + [sequence | 0x40] + endFrame }
}

/// D-STAR voice through a DExtra reflector, with an AMBE chip on the local network.
public actor DStarLink: VoiceLink {
    public struct Config: Sendable {
        public var reflector: String, host: Endpoint, module: String, vocoder: Endpoint, callsign: String
        public init(reflector: String, host: Endpoint, module: String, vocoder: Endpoint, callsign: String) {
            self.reflector = reflector; self.host = host; self.module = module; self.vocoder = vocoder; self.callsign = callsign
        }
    }
    public nonisolated let events: AsyncStream<LinkEvent>
    private let sink: AsyncStream<LinkEvent>.Continuation
    private let config: Config, module: UInt8
    private var socket: UDPLink?, chip: AMBEServer?, tasks: [Task<Void, Never>] = []
    private var linked = false, lastPacket = ContinuousClock.now, rxStream: UInt16?, rxLast = ContinuousClock.now
    private var txStream: UInt16?, sequence: UInt8 = 0, pending = 0, ending = false

    public init(_ config: Config) {
        self.config = config
        module = config.module.uppercased().utf8.first ?? 0x41
        (events, sink) = AsyncStream.makeStream()
    }

    public func connect() async {
        do {
            guard (0x41...0x5A).contains(module) else { throw LinkError.badAddress }
            let chip = try AMBEServer(config.vocoder)
            self.chip = chip
            try await chip.start(.dstar)
            guard self.chip != nil else { return }
            tasks.append(Task { for await r in chip.output { self.vocoder(r) } })
            let socket = try UDPLink(host: config.host.host, port: config.host.port)
            self.socket = socket
            tasks.append(Task { for await p in socket.packets { self.receive(p) } ; self.socketEnded() })
            tasks.append(Task { await self.run(socket) })
        } catch { fail(error as? LinkError ?? .unreachable) }
    }
    private func run(_ socket: UDPLink) async {
        for _ in 0..<5 where !linked {
            socket.send(DExtra.connect(callsign: config.callsign, module: module))
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
        }
        guard linked else { return fail(.timedOut) }
        var beat = 0
        while !Task.isCancelled {
            if beat % 10 == 0 { socket.send(DExtra.keepAlive(callsign: config.callsign)) }
            beat += 1
            try? await Task.sleep(for: .milliseconds(500))
            if rxStream != nil, ContinuousClock.now - rxLast > .seconds(1) { endReceive() }
            if ContinuousClock.now - lastPacket > .seconds(40) { return fail(.timedOut) }
        }
    }
    private func socketEnded() { if socket != nil { fail(.unreachable) } }
    private func fail(_ e: LinkError) { sink.yield(.failed(e)); disconnect() }
    public func disconnect() {
        if linked { socket?.send(DExtra.disconnect(callsign: config.callsign)) }
        linked = false; txStream = nil
        let (s, c) = (socket, chip); socket = nil; chip = nil
        s?.close()
        if let c { Task { await c.stop() } }
        tasks.forEach { $0.cancel() }; tasks = []
        sink.finish()
    }

    private func receive(_ d: [UInt8]) {
        lastPacket = .now
        if !linked, d.count == 14 || d.count == 11 {
            if d.count == 14, Array(d[10..<13]) == Array("NAK".utf8) { return fail(.refused) }
            linked = true
            sink.yield(.linked("\(config.reflector.uppercased()) \(config.module.uppercased())"))
        } else if d.starts(with: "DISCONNECT") { linked = false; fail(.closed)
        } else if d.starts(with: "DSVT"), d.count >= 27, txStream == nil {
            let stream = d.be16(12)
            rxLast = .now
            if d.count == 56 {
                guard rxStream != stream else { return }   // reflectors repeat the header
                if rxStream != nil { endReceive() }
                rxStream = stream
                let call = String(decoding: d[42..<50], as: UTF8.self).trimmingCharacters(in: .whitespaces)
                sink.yield(.receiving(call: call, sourceID: nil, target: config.reflector.uppercased()))
            } else if d.count == 27, stream == rxStream {
                if d[14] & 0x40 != 0 { return endReceive() }
                guard let chip else { return }
                let frame = Array(d[15..<24])
                Task { await chip.decode(frame) }
            }
        }
    }
    private func endReceive() { rxStream = nil; sink.yield(.receiveEnded) }

    private func vocoder(_ r: AMBEPacket.Reply) {
        switch r {
        case .speech(let pcm): if txStream == nil { sink.yield(.audio(pcm)) }
        case .channel(let frame):
            guard let stream = txStream else { return }
            pending = max(0, pending - 1)
            socket?.send(DExtra.frame(stream: stream, sequence: sequence, ambe: frame))
            sequence = (sequence + 1) % 21
            if ending, pending == 0 { finish() }
        default: break
        }
    }
    public func beginTransmit() {
        guard linked else { return }
        let stream = UInt16.random(in: 1...UInt16.max)
        txStream = stream; sequence = 0; pending = 0; ending = false
        let h = DExtra.header(stream: stream, reflector: config.reflector, module: module, callsign: config.callsign)
        for _ in 0..<5 { socket?.send(h) }
    }
    public func send(_ pcm: [Int16]) async {
        guard txStream != nil, !ending, let chip else { return }
        pending += 1
        await chip.encode(pcm)
    }
    public func endTransmit() async {
        guard let stream = txStream else { return }
        ending = true
        if pending == 0 { return finish() }
        try? await Task.sleep(for: .milliseconds(400))
        if txStream == stream { finish() }
    }
    private func finish() {
        guard let stream = txStream else { return }
        socket?.send(DExtra.end(stream: stream, sequence: sequence)); txStream = nil
    }
}
