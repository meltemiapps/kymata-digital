// SPDX-License-Identifier: GPL-3.0-or-later
// Kymata Digital. Copyright (C) 2026 Meltemi Apps.
import KymataCore
import SwiftData
import SwiftUI

@main
struct KymataDigitalApp: App {
    @State private var settings: OperatorSettings
    @State private var radio: RadioModel
    @State private var network: NetworkModel
    private let container: ModelContainer

    init() {
        let testing = ProcessInfo.processInfo.arguments.contains("-uitest")
        if testing { OperatorSettings.prepareForTesting(ProcessInfo.processInfo.arguments) }
        let settings = OperatorSettings(defaults: testing ? OperatorSettings.testDefaults : .standard,
                                        keychain: KeychainStore(service: testing ? "kymata.uitest" : "uk.co.meltemiapps.kymatadigital"))
        let network = NetworkModel(settings: settings, offline: testing)
        _settings = State(initialValue: settings)
        _network = State(initialValue: network)
        _radio = State(initialValue: RadioModel(settings: settings, network: network, audio: testing ? SilentAudio() : RadioAudio(), loopbackOnly: testing))
        do {
            container = try ModelContainer(for: QSO.self, configurations: ModelConfiguration(isStoredInMemoryOnly: testing, cloudKitDatabase: .none))
        } catch {
            fatalError("The logbook could not be opened: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings).environment(radio).environment(network)
                .tint(Color.accent)
        }
        .modelContainer(container)
    }
}
