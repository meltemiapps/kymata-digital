// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import KymataCore
import Testing
@testable import KymataDigital

@Suite struct KeychainTests {
    @Test func writeReadReplaceDelete() throws {
        let store = KeychainStore(service: "kymata.tests.\(UUID().uuidString)")
        #expect(try store.get("token") == nil)
        try store.set("eyJhbGciOi.first", for: "token")
        #expect(try store.get("token") == "eyJhbGciOi.first")
        try store.set("δεύτερο", for: "token")
        #expect(try store.get("token") == "δεύτερο")
        try store.delete("token")
        #expect(try store.get("token") == nil)
        try store.delete("token")
        try store.set("x", for: "token"); try store.set("", for: "token")
        #expect(try store.get("token") == nil)
    }
}

@MainActor @Suite(.serialized) struct ModelTests {
    let defaults: UserDefaults, keychain = KeychainStore(service: "kymata.tests.settings")
    let suite = "kymata.tests"
    init() {
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }
    /// Terms accepted, as after the first launch. dmrAsksForItsHardware checks the terms themselves.
    func settings() -> OperatorSettings { let s = OperatorSettings(defaults: defaults, keychain: keychain); s.acceptTerms(); return s }

    @Test func settingsSurviveRelaunch() throws {
        let a = settings()
        a.values.callsign = "SV9DEMO"; a.values.dmrID = "2021234"; a.values.customTalkgroups = [Talkgroup(id: 2350, name: "x")]
        try a.store("secret", as: .apiToken)
        let b = settings()
        #expect(b.values == a.values && b.secret(.apiToken) == "secret" && b.savedSecrets == [.apiToken])
        #expect(b.hotspotID == 202_123_401)
        b.eraseAll()
        let c = settings()
        #expect(c.values == OperatorSettings.Values() && c.secret(.apiToken).isEmpty)
    }
    @Test func secretsNeverReachPreferences() throws {
        let a = settings()
        try a.store("very-secret", as: .hotspotPassword); a.values.callsign = "SV9DEMO"
        let stored = defaults.data(forKey: "operator").map { String(decoding: $0, as: UTF8.self) } ?? ""
        #expect(stored.contains("SV9DEMO") && !stored.contains("very-secret"))
        a.eraseAll()
    }
    @Test func reinstallClearsOldSecrets() throws {
        try settings().store("old", as: .apiToken)
        defaults.removePersistentDomain(forName: suite)
        #expect(settings().secret(.apiToken).isEmpty)
    }

    func radio(_ s: OperatorSettings) -> RadioModel {
        RadioModel(settings: s, network: NetworkModel(settings: s, offline: true), audio: SilentAudio(), loopbackOnly: true)
    }
    func wait(_ what: Comment, seconds: Double = 5, _ done: () -> Bool) async {
        let end = Date.now + seconds
        while !done(), Date.now < end { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(done(), what)
    }
    @Test func licenceGateBlocksNetworkButNotEcho() async {
        let s = settings(), r = radio(s)
        s.values.reflector = M17Reflector.builtIn[0]
        r.connect(); await wait("linked") { r.isLinked }
        r.pressKey()
        #expect(r.problem == .gate(.invalidCallsign) && r.ptt.state == .idle)
        r.releaseKey(); s.values.callsign = "SV9DEMO"; r.pressKey()
        #expect(r.problem == .gate(.licenceNotConfirmed))
        r.releaseKey(); r.disconnect()
        s.values.callsign = ""; s.values.reflector = .echo
        #expect(r.gate.licenceConfirmed)
    }
    @Test func overThenSignOffLogsContact() async throws {
        let s = settings(), r = radio(s)
        s.values.callsign = "SV9DEMO"; s.values.licenceConfirmed = true; s.values.reflector = M17Reflector.builtIn[0]
        r.connect(); await wait("linked") { r.isLinked }
        r.pressKey()
        await wait("pre-roll") { r.ptt.state == .linking }
        let start = Date.now
        await wait("on air") { r.ptt.state == .onAir }
        #expect(Date.now.timeIntervalSince(start) > 0.9)
        await wait("meter moves") { r.txLevels.contains { $0 > 0.2 } }
        r.releaseKey()
        #expect(r.ptt.state == .idle && r.finishedContact == nil && r.lastOver != nil)
        await wait("reply heard") { r.lastHeard != nil && r.incoming == nil }
        r.signingOff = true
        r.pressKey(); await wait("on air again") { r.ptt.state == .onAir }
        r.releaseKey()
        let q = try #require(r.finishedContact)
        #expect(q.call == "ECHO" && q.stationCallsign == "SV9DEMO" && q.comment == "73" && q.talkgroup == "M17-M17 A" && q.mode == .m17)
        #expect(!r.signingOff && q.end >= q.start)
        r.disconnect(); s.eraseAll()
    }
    @Test func dmrAsksForItsHardware() {
        let s = settings(), r = RadioModel(settings: s, network: NetworkModel(settings: s, offline: true), audio: SilentAudio(), loopbackOnly: false)
        s.values.mode = .dmr; s.safety = .init()
        r.connect(); #expect(r.termsNeeded && r.problem == nil, "terms come first")
        s.acceptTerms(); r.termsNeeded = false
        r.connect(); #expect(r.problem == .gate(.invalidCallsign))
        s.values.callsign = "SV9DEMO"; r.connect(); #expect(r.problem == .gate(.missingDMRID))
        s.values.dmrID = "2021234"; r.connect(); #expect(r.problem == .setup(.vocoder))
        s.values.vocoder.host = "192.168.1.5"; r.connect(); #expect(r.problem == .setup(.network))
        #expect(r.linkState == .idle)
    }
    @Test func meterScale() {
        #expect(RadioModel.level([Int16](repeating: 0, count: 160)) == 0)
        #expect(RadioModel.level([Int16](repeating: 32767, count: 160)) == 1)
        #expect(RadioModel.level([]) == 0)
    }
}

@Suite struct ContentTests {
    @Test(arguments: ["el", "es", "it", "ja"]) func everyStringIsTranslated(_ language: String) throws {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj")), bundle = try #require(Bundle(path: path))
        let table = try #require(NSDictionary(contentsOf: bundle.bundleURL.appending(path: "Localizable.strings")) as? [String: String])
        #expect(table.count > 300)
        for (key, value) in table { #expect(!value.isEmpty, "\(key)") }
        #expect(table["Hold to talk"] != "Hold to talk")
        #expect(bundle.localizedString(forKey: "NSMicrophoneUsageDescription", value: nil, table: "InfoPlist").contains("Kymata"))
    }
    @Test @MainActor func lessonsAreComplete() {
        #expect(Set(Lesson.all.map(\.id)).count == 9)
        for l in Lesson.all { #expect(l.steps.count >= 3 && l.quiz.options.indices.contains(l.quiz.answer)) }
    }
    @Test func adifFileIsWritten() throws {
        let q = QSORecord(call: "SV9DEMO", stationCallsign: "2E0DEMO", mode: .m17, start: .now, end: .now)
        let url = try ADIFFile(records: [q], version: "1.0").write()
        let text = try String(contentsOf: url, encoding: .ascii)
        #expect(url.pathExtension == "adi" && text.contains("<ADIF_VER:5>3.1.4") && text.contains("<CALL:7>SV9DEMO"))
    }
    @Test func licencesAreBundled() {
        for n in ["GPL-3.0", "LGPL-2.1", "AppStorePermission"] { #expect(Bundle.main.url(forResource: n, withExtension: "txt") != nil) }
        #expect(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") != nil)
    }
    @Test func tonesStartAndEndSilent() {
        for t in [Tone.link, .go, .over, .warning] {
            let s = t.samples()
            #expect(!s.isEmpty && abs(s[0]) < 200 && abs(s[s.count - 1]) < 200)
        }
    }
}
