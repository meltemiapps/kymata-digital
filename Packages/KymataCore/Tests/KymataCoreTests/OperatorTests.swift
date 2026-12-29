// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import KymataCore

@Suite struct CallsignTests {
    @Test(arguments: ["M0ABC", "G4XYZ", "SV8ABC", "2E0AAA", "W1AW", "K1A", "EA4GKQ", "JA1YRL", "9A1AA", "SV8/M0ABC/P", "m0abc", "VK2025A"])
    func valid(_ c: String) { #expect(Callsign.isValid(c)) }
    @Test(arguments: ["", "ABC", "12345", "M0", "HELLO WORLD", "M0ABC!", "N0", "M0ABCDEFGH", "Μ0ΑΒΓ"])
    func invalid(_ c: String) { #expect(!Callsign.isValid(c)) }
    @Test func normalizes() {
        #expect(Callsign.normalize(" m0abc/p ") == "M0ABC/P")
        #expect(Callsign.base("SV8/M0ABC/P") == "M0ABC")
    }
}

@Suite struct BlockedStationTests {
    @Test func matchesTheHomeCallsign() {
        let b = BlockedStation.of("M0DEMO D", id: nil)
        #expect(b.call == "M0DEMO")
        for c in ["M0DEMO", "m0demo", "M0DEMO-9", "M0DEMO   B", "SV8/M0DEMO/P", "M0DEMO/M"] { #expect(b.matches(c, id: nil), "\(c)") }
        for c in ["M0DEMP", "M0DEM", "2M0DEMO", "", "?", "ID 2341234"] { #expect(!b.matches(c, id: nil), "\(c)") }
    }
    @Test func matchesByID() {
        let both = BlockedStation.of("SV9DEMO", id: 2_021_234)
        #expect(both.matches("ID 2021234", id: 2_021_234) && both.matches("SV9DEMO", id: nil) && both.matches("SV9DEMO", id: 2_021_235))
        #expect(!both.matches("?", id: nil))
        #expect(BlockedStation.typed(" 2341234 ") == BlockedStation(call: "", dmrID: 2_341_234))
        #expect(BlockedStation.of("ID 2341234", id: 2_341_234).title == "ID 2341234")
        for t in ["", "12", "hello", "?"] { #expect(BlockedStation.typed(t).isEmpty, "\(t)") }
        #expect(!BlockedStation.of("?", id: nil).matches("?", id: nil))
    }
}

@Suite struct PhoneticsTests {
    @Test func spellsCallsign() { #expect(Phonetics.spell("m0abc") == "Mike Zero Alfa Bravo Charlie") }
    @Test func spellsPortable() { #expect(Phonetics.spell("SV8X/P") == "Sierra Victor Eight X-ray Stroke Papa") }
    @Test func coversAlphabetAndDigits() {
        #expect(Phonetics.letters("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789").count == 36)
        #expect(Set(Phonetics.words.values).count == 37)
    }
    @Test func skipsUnknown() { #expect(Phonetics.letters("a b-?é").map(\.character) == ["A", "B"]) }
    @Test func cqScript() {
        #expect(CQScript.call(callsign: "M0ABC", talkgroup: "TG 235").contains("Mike Zero Alfa Bravo Charlie, calling CQ on TG 235"))
        #expect(CQScript.signOff(mine: "M0ABC", theirs: "SV8XYZ").contains("73"))
    }
}

@Suite struct ADIFTests {
    let start = Date(timeIntervalSince1970: 1_765_557_000)   // 2025-12-12 16:30:00 UTC
    func sample(_ mode: RadioMode, comment: String = "") -> QSORecord {
        QSORecord(call: "sv8xyz", stationCallsign: "M0ABC", mode: mode, talkgroup: "TG 235", name: "Γιώργος", comment: comment,
                  start: start, end: start + 95, dmrID: 2_021_234)
    }
    @Test func exactFields() {
        let r = ADIF.record(sample(.dmr))
        #expect(r.hasPrefix("<CALL:6>SV8XYZ <QSO_DATE:8>20251212 <TIME_ON:6>163000 <QSO_DATE_OFF:8>20251212 <TIME_OFF:6>163135 "))
        #expect(r.contains("<MODE:12>DIGITALVOICE <SUBMODE:3>DMR "))
        #expect(r.contains("<PROP_MODE:8>INTERNET "))
        #expect(r.hasSuffix("<EOR>\r\n"))
    }
    @Test func submodes() {
        #expect(ADIF.record(sample(.ysf)).contains("<SUBMODE:4>C4FM "))
        #expect(ADIF.record(sample(.dstar)).contains("<SUBMODE:5>DSTAR "))
        #expect(!ADIF.record(sample(.nxdn)).contains("SUBMODE"))
        #expect(ADIF.record(sample(.nxdn)).contains("<APP_KYMATADIGITAL_MODE:4>NXDN "))
    }
    @Test func header() {
        let d = ADIF.document([sample(.m17)], version: "1.0", created: start)
        #expect(d.contains("<ADIF_VER:5>3.1.4 <PROGRAMID:13>KymataDigital "))
        #expect(d.contains("<CREATED_TIMESTAMP:15>20251212 163000 <EOH>"))
        #expect(d.components(separatedBy: "<EOR>").count == 2)
    }
    /// Reads the file back by its declared lengths, which is how logging programs do it.
    @Test func declaredLengthsParse() throws {
        let text = ADIF.document([sample(.dmr, comment: "Καλημέρα <73> 日本")], version: "1.0")
        let bytes = Array(text.utf8)
        #expect(bytes.allSatisfy { $0 < 128 })
        var i = 0, fields: [String: String] = [:]
        while i < bytes.count {
            guard bytes[i] == UInt8(ascii: "<") else { i += 1; continue }
            let close = try #require(bytes[i...].firstIndex(of: UInt8(ascii: ">")))
            let parts = String(decoding: bytes[(i + 1)..<close], as: UTF8.self).split(separator: ":")
            i = close + 1
            guard parts.count == 2 else { continue }
            let n = try #require(Int(parts[1]))
            fields[String(parts[0])] = String(decoding: bytes[i..<(i + n)], as: UTF8.self); i += n
        }
        #expect(fields["NAME"] == "Giorgos")
        #expect(fields["COMMENT"]?.contains("<73>") == true)
        #expect(fields["CALL"] == "SV8XYZ")
    }
}

@Suite struct PTTTests {
    func gate(call: String = "M0ABC", licensed: Bool = true, mode: RadioMode = .m17, linked: Bool = true, busy: Bool = false, id: Int? = 2_351_234) -> PTTStateMachine.Gate {
        .init(callsign: call, licenceConfirmed: licensed, mode: mode, linked: linked, busy: busy, dmrID: id)
    }
    @Test func denials() {
        #expect(gate().denial == nil)
        #expect(gate(call: "").denial == .invalidCallsign)
        #expect(gate(licensed: false).denial == .licenceNotConfirmed)
        #expect(gate(mode: .ysf).denial == .modeHasNoVoice)
        #expect(gate(mode: .nxdn).denial == .modeHasNoVoice)
        #expect(gate(mode: .dmr, id: nil).denial == .missingDMRID)
        #expect(gate(mode: .dmr).denial == nil)
        #expect(gate(linked: false).denial == .notLinked)
        #expect(gate(busy: true).denial == .channelBusy)
    }
    @Test func deniedPressStaysIdle() {
        var m = PTTStateMachine()
        #expect(throws: PTTStateMachine.Denial.licenceNotConfirmed) { try m.press(at: 0, gate: gate(licensed: false)) }
        #expect(m.state == .idle)
        #expect(m.tick(at: 5) == nil)
    }
    @Test func preRollThenOnAir() throws {
        var m = PTTStateMachine()
        #expect(try m.press(at: 10, gate: gate()) == .startedLinking)
        #expect(m.tick(at: 10.99) == nil)
        #expect(abs(m.preRollProgress(at: 10.5) - 0.5) < 0.001)
        #expect(m.tick(at: 11) == .wentOnAir)
        #expect(m.state == .onAir)
        #expect(try m.press(at: 12, gate: gate()) == nil)
        #expect(m.release(at: 16) == .ended(5))
        #expect(m.state == .idle)
    }
    @Test func earlyReleaseSendsNothing() throws {
        var m = PTTStateMachine()
        _ = try m.press(at: 0, gate: gate())
        #expect(m.release(at: 0.4) == .cancelled)
        #expect(m.tick(at: 2) == nil)
    }
    @Test func timesOutAt180Seconds() throws {
        var m = PTTStateMachine()
        _ = try m.press(at: 0, gate: gate()); _ = m.tick(at: 1)
        #expect(m.tick(at: 180.9) == nil)
        #expect(m.remaining(at: 121) == 60)
        #expect(m.tick(at: 181) == .timedOut)
        #expect(try m.press(at: 182, gate: gate()) == nil)   // the key must be released first
        #expect(m.release(at: 183) == nil)
        #expect(try m.press(at: 184, gate: gate()) == .startedLinking)
    }
}
