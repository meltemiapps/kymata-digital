// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension Array where Element == UInt8 {
    func be16(_ i: Int) -> UInt16 { UInt16(self[i]) << 8 | UInt16(self[i + 1]) }
    func be24(_ i: Int) -> Int { Int(self[i]) << 16 | Int(self[i + 1]) << 8 | Int(self[i + 2]) }
    mutating func append16(_ v: UInt16) { append(UInt8(v >> 8)); append(UInt8(v & 0xFF)) }
    mutating func append24(_ v: Int) { append(UInt8(v >> 16 & 0xFF)); append(UInt8(v >> 8 & 0xFF)); append(UInt8(v & 0xFF)) }
    mutating func append32(_ v: UInt32) { append16(UInt16(v >> 16)); append16(UInt16(v & 0xFFFF)) }
    func starts(with ascii: String) -> Bool { starts(with: Array(ascii.utf8)) }
}

/// M17 addresses and checksum, written from the M17 protocol specification.
public enum M17 {
    static let alphabet = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-/.")
    static let broadcast: UInt64 = 0xFFFF_FFFF_FFFF
    static let standardLimit: UInt64 = 262_144_000_000_000   // 40^9

    /// Base-40, first character least significant, packed into 48 bits.
    public static func encode(address: String) -> [UInt8]? {
        let text = address.uppercased()
        var value: UInt64 = 0
        if text == "@ALL" { value = broadcast } else {
            guard (1...9).contains(text.count) else { return nil }
            for c in text.reversed() {
                guard let i = alphabet.firstIndex(of: c) else { return nil }
                value = value * 40 + UInt64(i)
            }
            guard value > 0 else { return nil }
        }
        return (0..<6).map { UInt8(value >> UInt64(40 - 8 * $0) & 0xFF) }
    }

    public static func decode(address bytes: [UInt8]) -> String? {
        guard bytes.count == 6 else { return nil }
        var value = bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        if value == broadcast { return "@ALL" }
        guard value > 0, value < standardLimit else { return nil }
        var out = ""
        while value > 0 { out.append(alphabet[Int(value % 40)]); value /= 40 }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// CRC-16 with polynomial 0x5935, initial value 0xFFFF, no reflection.
    public static func crc(_ data: some Sequence<UInt8>) -> UInt16 {
        data.reduce(UInt16(0xFFFF)) { crc, byte in
            (0..<8).reduce(crc ^ UInt16(byte) << 8) { c, _ in c & 0x8000 != 0 ? c << 1 ^ 0x5935 : c << 1 }
        }
    }

    /// The 54 byte stream packet reflectors carry: two Codec2 frames, 40 ms.
    public struct StreamPacket: Equatable, Sendable {
        public var streamID: UInt16, destination: String, source: String
        public var type: UInt16 = 0x0005            // stream mode, voice at 3200 bit/s, unencrypted, CAN 0
        public var meta = [UInt8](repeating: 0, count: 14)
        public var frameNumber: UInt16, isLast: Bool, payload: [UInt8]

        public init(streamID: UInt16, destination: String, source: String, frameNumber: UInt16, isLast: Bool, payload: [UInt8]) {
            self.streamID = streamID; self.destination = destination; self.source = source
            self.frameNumber = frameNumber; self.isLast = isLast; self.payload = payload
        }
        public func encoded() -> [UInt8]? {
            guard let dst = M17.encode(address: destination), let src = M17.encode(address: source),
                  meta.count == 14, payload.count == 16 else { return nil }
            var d = Array("M17 ".utf8)
            d.append16(streamID); d += dst + src; d.append16(type); d += meta
            d.append16(frameNumber & 0x7FFF | (isLast ? 0x8000 : 0)); d += payload
            d.append16(M17.crc(d))
            return d
        }
        public init?(_ d: [UInt8]) {
            guard d.count == 54, d.starts(with: "M17 "), M17.crc(d[0..<52]) == d.be16(52),
                  let src = M17.decode(address: Array(d[12..<18])) else { return nil }
            streamID = d.be16(4); destination = M17.decode(address: Array(d[6..<12])) ?? ""; source = src
            type = d.be16(18); meta = Array(d[20..<34])
            frameNumber = d.be16(34) & 0x7FFF; isLast = d[34] & 0x80 != 0; payload = Array(d[36..<52])
        }
        /// Handles both the original TYPE layout and the M17 v3 layout, whose top nibble is never zero.
        public var isPlayableVoice: Bool {
            if type & 0xF000 != 0 { return type >> 12 == 2 && type >> 9 & 3 == 0 }
            return type & 1 == 1 && type >> 1 & 3 == 2 && type >> 3 & 3 == 0
        }
    }

    static func control(_ magic: String, callsign: String, module: Character? = nil) -> [UInt8]? {
        guard let cs = encode(address: callsign) else { return nil }
        return Array(magic.utf8) + cs + (module?.asciiValue.map { [$0] } ?? [])
    }
}

/// An M17 reflector. Host names come from the operator or the short built-in list.
public struct M17Reflector: Hashable, Codable, Sendable {
    public var name: String, host: String, port: UInt16, module: String
    public init(name: String, host: String, port: UInt16 = 17000, module: String) {
        self.name = name; self.host = host; self.port = port; self.module = module
    }
}
