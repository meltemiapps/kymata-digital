// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Packets of the DVSI AMBE-3000 chip, as relayed over UDP by AMBEserver (ThumbDV, DVstick, DVMEGA DVstick 30).
/// The app contains no vocoder for these modes. The operator's licensed chip does all the coding.
public enum AMBEPacket {
    public enum Rate: Sendable {
        case dstar, dmr
        var parameters: [UInt8] {
            switch self {
            case .dstar: [0x01, 0x30, 0x07, 0x63, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x48]
            case .dmr: [0x04, 0x31, 0x07, 0x54, 0x24, 0x00, 0x00, 0x00, 0x00, 0x00, 0x6F, 0x48]
            }
        }
    }
    public enum Reply: Equatable, Sendable { case ready, rateSet, channel([UInt8]), speech([Int16]), other }

    static func packet(_ type: UInt8, _ body: [UInt8]) -> [UInt8] {
        [0x61, UInt8(body.count >> 8), UInt8(body.count & 0xFF), type] + body
    }
    static func withParity(_ type: UInt8, _ body: [UInt8]) -> [UInt8] {
        let p = packet(type, body + [0x2F, 0])
        return p.dropLast() + [p[1..<(p.count - 1)].reduce(0, ^)]
    }
    // The chip checks parity after a reset, until told not to.
    static let reset = withParity(0, [0x33])
    static let disableParity = withParity(0, [0x3F, 0x00])
    static func setRate(_ rate: Rate) -> [UInt8] { packet(0, [0x0A] + rate.parameters) }
    /// Asks the chip its name ("AMBE3000R"). It changes nothing on the chip, so it is safe to send to any address.
    static let productID = packet(0, [0x30])
    static func productName(_ d: [UInt8]) -> String? {
        guard d.count > 5, d[0] == 0x61, d[3] == 0, d[4] == 0x30 else { return nil }
        let name = String(decoding: d[5...].prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }
    static func encode(_ pcm: [Int16]) -> [UInt8] {
        var body: [UInt8] = [0x00, 160]
        for i in 0..<160 { body.append16(UInt16(bitPattern: i < pcm.count ? pcm[i] : 0)) }
        return packet(2, body)
    }
    static func decode(_ frame: [UInt8]) -> [UInt8] { packet(1, [0x01, UInt8(frame.count * 8)] + frame) }

    static func parse(_ d: [UInt8]) -> Reply {
        guard d.count >= 5, d[0] == 0x61 else { return .other }
        switch (d[3], d[4]) {
        case (0, 0x39): return .ready
        case (0, 0x0A): return .rateSet
        case (1, 0x01) where d.count >= 15 && d[5] == 72: return .channel(Array(d[6..<15]))
        case (2, 0x00) where d.count >= 6 + Int(d[5]) * 2: return .speech((0..<Int(d[5])).map { Int16(bitPattern: d.be16(6 + $0 * 2)) })
        default: return .other
        }
    }
}

public struct Endpoint: Hashable, Codable, Sendable {
    public var host: String, port: UInt16
    public init(host: String, port: UInt16) { self.host = host; self.port = port }
}

/// Session with one AMBE chip.
actor AMBEServer {
    nonisolated let output: AsyncStream<AMBEPacket.Reply>
    private let sink: AsyncStream<AMBEPacket.Reply>.Continuation
    private let socket: UDPLink
    private var reader: Task<Void, Never>?
    private var seen: [AMBEPacket.Reply] = []

    init(_ endpoint: Endpoint) throws(LinkError) {
        socket = try UDPLink(host: endpoint.host, port: endpoint.port)
        (output, sink) = AsyncStream.makeStream()
    }

    func start(_ rate: AMBEPacket.Rate) async throws(LinkError) {
        reader = Task { for await d in socket.packets { self.handle(AMBEPacket.parse(d)) } }
        // Some servers own the reset line and stay silent on a soft reset, so only the rate reply is required.
        _ = await ask(AMBEPacket.reset, expecting: .ready, tries: 2)
        socket.send(AMBEPacket.disableParity)
        try? await Task.sleep(for: .milliseconds(100))
        guard await ask(AMBEPacket.setRate(rate), expecting: .rateSet, tries: 5) else { throw .vocoder }
    }
    private func ask(_ packet: [UInt8], expecting reply: AMBEPacket.Reply, tries: Int) async -> Bool {
        seen = []
        for _ in 0..<tries {
            socket.send(packet)
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(50))
                if seen.contains(reply) { return true }
                if Task.isCancelled { return false }
            }
        }
        return false
    }
    private func handle(_ reply: AMBEPacket.Reply) {
        switch reply {
        case .channel, .speech: sink.yield(reply)
        default: seen.append(reply)
        }
    }
    func encode(_ pcm: [Int16]) { socket.send(AMBEPacket.encode(pcm)) }
    func decode(_ frame: [UInt8]) { socket.send(AMBEPacket.decode(frame)) }
    func stop() { reader?.cancel(); socket.close(); sink.finish() }
}
