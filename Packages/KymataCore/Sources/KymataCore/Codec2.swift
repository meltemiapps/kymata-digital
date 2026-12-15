// SPDX-License-Identifier: GPL-3.0-or-later
import CCodec2

/// Codec2 at 3200 bit/s: 160 samples of 8 kHz mono in, 8 bytes out, every 20 ms.
/// Holds codec state, so each stream owns its own instance.
public final class Codec2Codec {
    public static let samples = 160, bytes = 8
    private let state: OpaquePointer

    public init?() {
        guard let s = codec2_create(CODEC2_MODE_3200) else { return nil }
        state = s
    }
    deinit { codec2_destroy(state) }

    public func encode(_ pcm: [Int16]) -> [UInt8] {
        var input = Array(pcm.prefix(Self.samples))
        input += [Int16](repeating: 0, count: Self.samples - input.count)
        var out = [UInt8](repeating: 0, count: Self.bytes)
        codec2_encode(state, &out, &input)
        return out
    }
    public func decode(_ data: [UInt8]) -> [Int16] {
        var out = [Int16](repeating: 0, count: Self.samples)
        guard data.count == Self.bytes else { return out }
        codec2_decode(state, &out, data)
        return out
    }
}
