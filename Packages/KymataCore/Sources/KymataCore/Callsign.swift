// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Amateur radio callsign parsing and validation.
public enum Callsign {
    /// Uppercases and strips anything that cannot be part of a callsign.
    public static func normalize(_ raw: String) -> String {
        String(raw.uppercased().unicodeScalars.filter {
            ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "/"
        }.map(Character.init))
    }

    /// ITU-style check: optional prefix/, a 1–3 character prefix holding a letter, a digit, a
    /// 1–4 character suffix ending in a letter, optional /suffix. It proves the shape, not the licence.
    public static func isValid(_ raw: String) -> Bool {
        let call = raw.trimmingCharacters(in: .whitespaces).uppercased()
        let core = "(?:[A-Z]{1,2}|[A-Z][0-9]|[0-9][A-Z]{1,2})[0-9]{1,4}[A-Z0-9]{0,3}[A-Z]"
        let pattern = "^(?:[A-Z0-9]{1,4}/)?\(core)(?:/[A-Z0-9]{1,4})?$"
        return call.range(of: pattern, options: .regularExpression) != nil
    }

    /// The home callsign without portable prefixes or suffixes: "SV8/M0ABC/P" gives "M0ABC".
    public static func base(_ raw: String) -> String {
        let parts = normalize(raw).split(separator: "/").map(String.init)
        return parts.filter { isValid($0) }.max { $0.count < $1.count }
            ?? parts.max { $0.count < $1.count } ?? ""
    }
}

/// A station the operator does not want to hear. Networks name stations by callsign, by DMR ID or by both.
public struct BlockedStation: Codable, Hashable, Sendable {
    public var call: String
    public var dmrID: Int?
    public init(call: String, dmrID: Int? = nil) { self.call = call; self.dmrID = dmrID }

    public var isEmpty: Bool { call.isEmpty && dmrID == nil }
    public var title: String { call.isEmpty ? "ID \(dmrID.map(String.init) ?? "")" : call }
    public func matches(_ name: String, id: Int?) -> Bool {
        (dmrID != nil && dmrID == id) || (!call.isEmpty && call == Self.key(name))
    }

    public static func of(_ name: String, id: Int?) -> BlockedStation { BlockedStation(call: key(name), dmrID: id) }
    /// What the operator types: a callsign, or a DMR ID.
    public static func typed(_ text: String) -> BlockedStation {
        let t = text.trimmingCharacters(in: .whitespaces)
        if let id = Int(t) { return BlockedStation(call: "", dmrID: DMRID.isValid(id) ? id : nil) }
        return of(t, id: nil)
    }
    /// The home callsign, without the module or device that M17 and D-STAR add: "M0DEMO D" and "M0DEMO-9" both give "M0DEMO".
    static func key(_ name: String) -> String {
        let first = name.trimmingCharacters(in: .whitespaces).split(whereSeparator: { " -._".contains($0) }).first.map(String.init) ?? ""
        let base = Callsign.base(first)
        return Callsign.isValid(base) ? base : ""
    }
}

/// ICAO/ITU/NATO spelling alphabet.
public enum Phonetics {
    static let words: [Character: String] = [
        "A": "Alfa", "B": "Bravo", "C": "Charlie", "D": "Delta", "E": "Echo", "F": "Foxtrot",
        "G": "Golf", "H": "Hotel", "I": "India", "J": "Juliett", "K": "Kilo", "L": "Lima",
        "M": "Mike", "N": "November", "O": "Oscar", "P": "Papa", "Q": "Quebec", "R": "Romeo",
        "S": "Sierra", "T": "Tango", "U": "Uniform", "V": "Victor", "W": "Whiskey",
        "X": "X-ray", "Y": "Yankee", "Z": "Zulu",
        "0": "Zero", "1": "One", "2": "Two", "3": "Three", "4": "Four", "5": "Five",
        "6": "Six", "7": "Seven", "8": "Eight", "9": "Nine", "/": "Stroke",
    ]

    public struct Letter: Identifiable, Hashable, Sendable {
        public let id: Int
        public let character: Character
        public let word: String
    }

    public static func letters(_ text: String) -> [Letter] {
        text.uppercased().compactMap { c in words[c].map { (c, $0) } }
            .enumerated().map { Letter(id: $0.offset, character: $0.element.0, word: $0.element.1) }
    }

    public static func spell(_ text: String) -> String {
        letters(text).map(\.word).joined(separator: " ")
    }
}

/// On-air scripts. These stay in English, the common language of international calling.
public enum CQScript {
    public static func call(callsign: String, talkgroup: String) -> String {
        "CQ CQ CQ, this is \(callsign), \(Phonetics.spell(callsign)), calling CQ on \(talkgroup) and listening."
    }
    public static func answer(mine: String, theirs: String) -> String {
        "\(theirs), this is \(mine), \(Phonetics.spell(mine)). Good day and thanks for the call. You are five and nine. Back to you. \(theirs), \(mine)."
    }
    public static func signOff(mine: String, theirs: String) -> String {
        "\(theirs), this is \(mine). Thank you for the contact, 73 and good DX. \(mine), clear."
    }
}
