// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Builds the 33 byte DMR bursts of ETSI TS 102 361-1 that the Homebrew protocol carries.
public enum DMRBurst {
    public enum Kind: UInt8, Sendable { case voiceHeader = 1, terminator = 2 }
    public static let silence: [UInt8] = [0xB9, 0xE8, 0x81, 0x52, 0x61, 0x73, 0x00, 0x2A, 0x6B]
    static let audioSync: [UInt8] = [0x07, 0xF7, 0xD5, 0xDD, 0x57, 0xDF, 0xD0]   // mobile sourced
    static let dataSync: [UInt8] = [0x0D, 0x5D, 0x7F, 0x77, 0xFD, 0x75, 0x70]

    static func bits(_ bytes: [UInt8]) -> [Bool] { bytes.flatMap { b in (0..<8).map { b >> (7 - $0) & 1 == 1 } } }
    static func bytes(_ bits: ArraySlice<Bool>) -> [UInt8] {
        stride(from: bits.startIndex, to: bits.endIndex, by: 8).map { i in
            bits[i..<min(i + 8, bits.endIndex)].enumerated().reduce(UInt8(0)) { $0 | ($1.element ? 0x80 >> UInt8($1.offset) : 0) }
        }
    }

    // MARK: Link control

    /// Full link control: opcode, feature set, options, destination, source.
    static func linkControl(source: Int, destination: Int, group: Bool) -> [UInt8] {
        var lc: [UInt8] = [group ? 0 : 3, 0, 0]
        lc.append24(destination); lc.append24(source)
        return lc
    }

    static func gfMultiply(_ a: UInt8, _ b: UInt8) -> UInt8 {
        var (a, b, r) = (a, b, UInt8(0))
        while b > 0 {
            if b & 1 == 1 { r ^= a }
            a = a & 0x80 != 0 ? a << 1 ^ 0x1D : a << 1
            b >>= 1
        }
        return r
    }
    /// Reed-Solomon (12,9) parity over GF(256).
    static func rs129(_ message: [UInt8]) -> [UInt8] {
        var p: [UInt8] = [0, 0, 0]
        for m in message {
            let d = m ^ p[2]
            p = [gfMultiply(64, d), p[0] ^ gfMultiply(56, d), p[1] ^ gfMultiply(14, d)]
        }
        return [p[2], p[1], p[0]]
    }

    static func parity(_ d: [Bool], _ taps: [Int]) -> Bool { taps.reduce(false) { $0 != d[$1] } }
    static let rowTaps = [[0, 1, 2, 3, 5, 7, 8], [1, 2, 3, 4, 6, 8, 9], [2, 3, 4, 5, 7, 9, 10], [0, 1, 2, 4, 6, 7, 10]]
    static let columnTaps = [[0, 1, 3, 5, 6], [0, 1, 2, 4, 6, 7], [0, 1, 2, 3, 5, 7, 8], [0, 2, 4, 5, 8]]

    /// Block product turbo code (196,96), interleaved.
    static func bptc(_ data: [UInt8]) -> [Bool] {
        var grid = [Bool](repeating: false, count: 196), source = bits(data)[...]
        for row in 0..<9 {
            for column in (row == 0 ? 3 : 0)..<11 { grid[1 + row * 15 + column] = source.removeFirst() }
            let r = Array(grid[(1 + row * 15)..<(12 + row * 15)])
            for (i, taps) in rowTaps.enumerated() { grid[12 + row * 15 + i] = parity(r, taps) }
        }
        for column in 0..<15 {
            let c = (0..<9).map { grid[1 + column + $0 * 15] }
            for (i, taps) in columnTaps.enumerated() { grid[1 + column + (9 + i) * 15] = parity(c, taps) }
        }
        var out = [Bool](repeating: false, count: 196)
        for i in 0..<196 { out[i * 181 % 196] = grid[i] }
        return out
    }

    /// Slot type under Golay (20,8). The code is linear, so eight basis words generate it.
    static func slotType(colorCode: UInt8, kind: Kind) -> [Bool] {
        let basis: [UInt16] = [0xB08E, 0xE093, 0x70A9, 0x60DC, 0x7036, 0xD06C, 0x90D9, 0xA03D]
        let value = colorCode << 4 | kind.rawValue
        let sum = (0..<8).reduce(UInt16(0)) { value >> $1 & 1 == 1 ? $0 ^ basis[$1] : $0 }
        return Array(bits([value, UInt8(sum & 0xFF), UInt8(sum >> 8)])[0..<20])
    }

    /// Embedded signalling under the quadratic residue (16,7) code.
    static func emb(colorCode: UInt8, lcss: UInt8) -> [Bool] {
        let basis: [UInt16] = [0x0273, 0x04E5, 0x09C9, 0x11E2, 0x21B7, 0x411E, 0x804F]
        let value = (colorCode << 4 | lcss << 1) >> 1
        let word = (0..<7).reduce(UInt16(0)) { value >> $1 & 1 == 1 ? $0 ^ basis[$1] : $0 }
        return bits([UInt8(word >> 8), UInt8(word & 0xFF)])
    }

    /// The link control spread over bursts B–E of a superframe: four 32 bit fragments.
    static func embeddedFragments(_ lc: [UInt8]) -> [[Bool]] {
        let crc = lc.reduce(0) { $0 + Int($1) } % 31
        var grid = [Bool](repeating: false, count: 128), source = bits(lc)[...]
        for row in 0..<7 {
            let width = row < 2 ? 11 : 10
            for column in 0..<width { grid[row * 16 + column] = source.removeFirst() }
            if row >= 2 { grid[row * 16 + 10] = crc >> (6 - row) & 1 == 1 }
            let r = Array(grid[(row * 16)..<(row * 16 + 11)])
            for (i, taps) in (rowTaps + [[0, 2, 5, 6, 8, 9, 10]]).enumerated() { grid[row * 16 + 11 + i] = parity(r, taps) }
        }
        for column in 0..<16 { grid[112 + column] = parity((0..<7).map { grid[$0 * 16 + column] }, Array(0..<7)) }
        let columns = (0..<16).flatMap { c in (0..<8).map { grid[$0 * 16 + c] } }
        return (0..<4).map { Array(columns[($0 * 32)..<($0 * 32 + 32)]) }
    }

    // MARK: Bursts

    static func control(_ kind: Kind, source: Int, destination: Int, group: Bool, colorCode: UInt8 = 1) -> [UInt8] {
        let lc = linkControl(source: source, destination: destination, group: group)
        let mask: UInt8 = kind == .voiceHeader ? 0x96 : 0x99
        let info = bptc(lc + rs129(lc).map { $0 ^ mask }), slot = slotType(colorCode: colorCode, kind: kind)
        let middle = Array(bits(dataSync)[4..<52])
        return bytes((info[0..<98] + slot[0..<10] + middle + slot[10..<20] + info[98..<196])[...])
    }

    /// One 60 ms voice burst of three 9 byte vocoder frames. `index` is 0...5 in the superframe.
    static func voice(_ ambe: [UInt8], index: Int, fragments: [[Bool]], colorCode: UInt8 = 1) -> [UInt8] {
        let a = bits(ambe), middle: [Bool]
        if index == 0 { middle = Array(bits(audioSync)[4..<52]) } else {
            let lcss: UInt8 = [0, 1, 3, 3, 2, 0][index]
            let e = emb(colorCode: colorCode, lcss: lcss)
            let fragment = index < 5 ? fragments[index - 1] : [Bool](repeating: false, count: 32)
            middle = e[0..<8] + fragment + e[8..<16]
        }
        return bytes((a[0..<108] + middle + a[108..<216])[...])
    }

    /// The three 9 byte vocoder frames inside a voice burst.
    static func vocoderFrames(_ burst: [UInt8]) -> [[UInt8]] {
        let b = bits(burst), payload = Array(b[0..<108] + b[156..<264])
        return (0..<3).map { bytes(payload[($0 * 72)..<($0 * 72 + 72)]) }
    }
}
