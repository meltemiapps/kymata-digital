// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum RadioMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case dmr, m17, dstar, ysf, nxdn
    public var id: String { rawValue }

    public var pillTitle: String {
        switch self {
        case .dmr: "DMR (BM)"
        case .m17: "M17 (Codec2)"
        case .dstar: "D-STAR"
        case .ysf: "YSF"
        case .nxdn: "NXDN"
        }
    }
    public var shortName: String {
        switch self {
        case .dmr: "DMR"; case .m17: "M17"; case .dstar: "D-STAR"; case .ysf: "YSF"; case .nxdn: "NXDN"
        }
    }
    /// Submodes of DIGITALVOICE that ADIF 3.1.4 enumerates. NXDN has none.
    var adifSubmode: String? {
        switch self {
        case .dmr: "DMR"; case .m17: "M17"; case .dstar: "DSTAR"; case .ysf: "C4FM"; case .nxdn: nil
        }
    }
    /// Whether the app itself can carry voice. YSF and NXDN are controlled on the hotspot.
    public var carriesVoice: Bool { self == .dmr || self == .m17 || self == .dstar }
    /// These modes use a vocoder that only runs in the operator's own AMBE hardware.
    public var needsVocoderHardware: Bool { self == .dmr || self == .dstar }
}

public struct Talkgroup: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var name: String
    public init(id: Int, name: String) { self.id = id; self.name = name }
    public static let disconnect = 4000
    public static let presets = [Talkgroup(id: 91, name: "Worldwide"), Talkgroup(id: 235, name: "UK Wide"),
                                 Talkgroup(id: 202, name: "Greece")]
    /// Talkgroup IDs are 24 bits on air.
    public static func isValid(_ id: Int) -> Bool { (1...16_777_215).contains(id) }
}

public enum DMRID {
    /// Personal IDs have seven digits.
    public static func isValid(_ id: Int) -> Bool { (1_000_000...9_999_999).contains(id) }
    /// Hotspots log in with the operator's ID plus a two digit suffix.
    public static func isValidHotspot(_ id: Int) -> Bool { isValid(id) || (100_000_000...999_999_999).contains(id) }
}
