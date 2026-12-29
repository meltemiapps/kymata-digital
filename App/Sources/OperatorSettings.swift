// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import KymataCore
import Observation

/// Everything the operator enters. Plain values sit in this app's preferences, secrets in the keychain.
@MainActor @Observable
final class OperatorSettings {
    struct Values: Codable, Equatable {
        var callsign = "", dmrID = "", hotspotSuffix = "01", licenceConfirmed = false, courtesyTones = true
        var mode = RadioMode.m17, talkgroup = 91, customTalkgroups: [Talkgroup] = []
        var reflector = M17Reflector.echo, customReflector = M17Reflector(name: "", host: "", module: "A")
        var master = Endpoint(host: "", port: 62031)
        var vocoder = Endpoint(host: "", port: 2460)
        var dstarReflector = "", dstarHost = Endpoint(host: "", port: 30001), dstarModule = "A"
        var hotspot = HotspotConfig()
        var finishedLessons: Set<String> = []
    }
    enum Secret: String, CaseIterable { case apiToken = "brandmeister-api-token", hotspotPassword = "brandmeister-hotspot-password", remotePassword = "hotspot-remote-password", openSpotPassword = "openspot-password" }

    var values: Values { didSet { if values != oldValue { save() } } }
    /// Kept apart from Values so settings saved by older versions still load.
    struct Safety: Codable, Equatable { var acceptedTerms = 0, blocked: [BlockedStation] = [] }
    var safety: Safety { didSet { if safety != oldValue { defaults.set(try? JSONEncoder().encode(safety), forKey: Self.safetyKey) } } }
    private(set) var savedSecrets: Set<Secret> = []
    private let defaults: UserDefaults, keychain: KeychainStore
    private static let key = "operator", safetyKey = "safety"
    /// Goes up when the terms change in a way that needs a new yes.
    static let terms = 1

    init(defaults: UserDefaults, keychain: KeychainStore) {
        self.defaults = defaults; self.keychain = keychain
        values = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Values.self, from: $0) } ?? Values()
        safety = defaults.data(forKey: Self.safetyKey).flatMap { try? JSONDecoder().decode(Safety.self, from: $0) } ?? Safety()
        // iOS keeps keychain items when an app is deleted, so a fresh install clears what an old one left.
        if !defaults.bool(forKey: "installed") {
            for s in Secret.allCases { try? keychain.delete(s.rawValue) }
            defaults.set(true, forKey: "installed")
        }
        savedSecrets = Set(Secret.allCases.filter { ((try? keychain.get($0.rawValue)) ?? nil) != nil })
    }
    private func save() { defaults.set(try? JSONEncoder().encode(values), forKey: Self.key) }

    func secret(_ s: Secret) -> String { ((try? keychain.get(s.rawValue)) ?? nil) ?? "" }
    func store(_ value: String, as s: Secret) throws {
        try keychain.set(value, for: s.rawValue)
        if value.isEmpty { savedSecrets.remove(s) } else { savedSecrets.insert(s) }
    }
    func eraseAll() {
        for s in Secret.allCases { try? keychain.delete(s.rawValue) }
        savedSecrets = []; values = Values(); safety = Safety()
        defaults.removeObject(forKey: Self.key); defaults.removeObject(forKey: Self.safetyKey)
    }

    var dmrID: Int? { Int(values.dmrID).flatMap { DMRID.isValid($0) ? $0 : nil } }
    /// The ID a hotspot logs in with: the personal ID and a two digit suffix.
    var hotspotID: Int? { dmrID.flatMap { id in values.hotspotSuffix.isEmpty ? id : Int("\(id)\(values.hotspotSuffix)") } }
    var callsignIsValid: Bool { Callsign.isValid(values.callsign) }
    var scriptCallsign: String { callsignIsValid ? values.callsign : "N0CALL" }
    var talkgroups: [Talkgroup] { Talkgroup.presets + values.customTalkgroups }

    var termsAccepted: Bool { safety.acceptedTerms >= Self.terms }
    func acceptTerms() { safety.acceptedTerms = Self.terms }
    func isBlocked(_ name: String, id: Int?) -> Bool { safety.blocked.contains { $0.matches(name, id: id) } }
    func block(_ s: BlockedStation) {
        guard !s.isEmpty else { return }
        safety.blocked = safety.blocked.filter { $0.call != s.call || $0.dmrID != s.dmrID } + [s]
    }
    func unblock(_ s: BlockedStation) { safety.blocked.removeAll { $0 == s } }

    static let testDefaults = UserDefaults(suiteName: "kymata.uitest") ?? .standard
    static func prepareForTesting(_ arguments: [String]) {
        testDefaults.removePersistentDomain(forName: "kymata.uitest")
        if !arguments.contains("-terms") { testDefaults.set(try? JSONEncoder().encode(Safety(acceptedTerms: terms)), forKey: safetyKey) }
        guard arguments.contains("-licensed") else { return }
        var v = Values()
        v.callsign = "SV9DEMO"; v.dmrID = "2021234"; v.licenceConfirmed = true
        testDefaults.set(try? JSONEncoder().encode(v), forKey: key)
    }
}

extension M17Reflector {
    /// Plays your own audio back. Nothing is sent over the network.
    static let echo = M17Reflector(name: "ECHO", host: "", module: "A")
    static let builtIn = [M17Reflector(name: "M17-M17", host: "107.191.121.105", module: "A"),
                          M17Reflector(name: "M17-002", host: "urf001.cumbriacq.com", module: "A"),
                          M17Reflector(name: "M17-ITA", host: "44.31.102.131", module: "A")]
    var isEcho: Bool { name == "ECHO" && host.isEmpty }
}
