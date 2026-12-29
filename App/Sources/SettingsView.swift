// SPDX-License-Identifier: GPL-3.0-or-later
import KymataCore
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    @Environment(NetworkModel.self) private var network
    @Environment(\.modelContext) private var context
    @Environment(\.openStationMenu) private var openStationMenu
    @State private var callsignLooksWrong = false
    @State private var confirmsErase = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            SwiftUI.Section {
                CallsignField(call: $settings.values.callsign) { callsignLooksWrong = !settings.values.callsign.isEmpty && !settings.callsignIsValid }.accessibilityIdentifier("callsign-field")
                    .named("Callsign")
                TextField("DMR ID (7 digits)", text: digits($settings.values.dmrID, 7), prompt: Text(verbatim: "1234567")).keyboardType(.numberPad).accessibilityIdentifier("dmrid-field")
                    .named("DMR ID (7 digits)")
                Toggle("I hold an amateur radio licence", isOn: $settings.values.licenceConfirmed).tint(.midAegean)
            } header: { Text("Operator") } footer: {
                // Judged only once typing ends: half a callsign never looks right.
                Text(callsignLooksWrong ? "That does not look like a callsign."
                     : "Your callsign goes out on air and to the network you connect to, as licence rules require. It goes nowhere else.")
            }
            SwiftUI.Section { Toggle("Courtesy tones", isOn: $settings.values.courtesyTones).tint(.midAegean).accessibilityIdentifier("tones-toggle") }
                header: { Text("Sound") } footer: { Text("Short beeps when you can speak and when an over ends. They are never transmitted.") }


            SwiftUI.Section {
                host("Hotspot address", $settings.values.hotspot.host, prompt: "192.168.1.50").accessibilityIdentifier("hotspot-host")
                Picker("Type", selection: Binding(get: { settings.values.hotspot.kind ?? .piStar }, set: { settings.values.hotspot.kind = $0 })) {
                    ForEach(HotspotKind.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) }
                }
                if settings.values.hotspot.kind == .openSpot { SecretField("openSPOT password", secret: .openSpotPassword) }
                if let lesson = Lesson.all.first(where: { $0.id == "hotspot" }) {
                    NavigationLink { LessonView(lesson: lesson) } label: { Text("How to connect your hotspot") }
                }
            } header: { Text("My hotspot (Pi-Star, WPSD)") } footer: {
                Text("The easiest way to set this is Logbook, then My hotspot, then Find my hotspot. Your phone must be on the same Wi-Fi as the hotspot. Nothing changes on the hotspot.")
            }
            SwiftUI.Section {
                SecretField("API key", secret: .apiToken)
                TextField("Hotspot suffix (2 digits)", text: digits($settings.values.hotspotSuffix, 2), prompt: Text(verbatim: "01")).keyboardType(.numberPad)
                    .named("Hotspot suffix (2 digits)")
                SecretField("Hotspot password", secret: .hotspotPassword)
                host("Server address", $settings.values.master.host)
                port($settings.values.master.port)
            } header: { Text(verbatim: "BrandMeister") } footer: { Text("Create the API key and the hotspot password in BrandMeister SelfCare. Both are kept in this device's keychain.") }

            SwiftUI.Section {
                host("AMBEserver address", $settings.values.vocoder.host).accessibilityIdentifier("vocoder-host")
                port($settings.values.vocoder.port)
            } header: { Text("AMBE hardware (ThumbDV, DVMEGA)") } footer: { Text("DMR and D-STAR voice is coded by your own AMBE chip, shared on your network with AMBEserver. The app contains no AMBE software.") }

            SwiftUI.Section {
                Picker("Connection", selection: $settings.values.hotspot.interface) {
                    Text("Current (MQTT)").tag(HotspotConfig.Interface.mqtt); Text("Older (UDP)").tag(HotspotConfig.Interface.udp)
                }
                .onChange(of: settings.values.hotspot.interface) { _, new in settings.values.hotspot.port = new == .mqtt ? 1883 : 7642 }
                port($settings.values.hotspot.port)
                if settings.values.hotspot.interface == .mqtt {
                    LabeledContent("MQTT name") { TextField(text: $settings.values.hotspot.name) { Text(verbatim: "host") }.multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    LabeledContent("User name") { TextField("Optional", text: $settings.values.hotspot.username).multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    SecretField("Password", secret: .remotePassword)
                }
            } header: { Text("Mode switching (optional)") } footer: { Text("Only needed to switch your hotspot between modes from the app in YSF and NXDN. It uses the hotspot address above. Turn on Remote Control in the hotspot's MMDVM settings first, and only use this on a network you trust.") }

            SwiftUI.Section("M17 reflector") {
                LabeledContent("Name") { TextField(text: $settings.values.customReflector.name) { Text(verbatim: "M17-XXX") }.multilineTextAlignment(.trailing).textInputAutocapitalization(.characters).autocorrectionDisabled() }
                host("Address", $settings.values.customReflector.host)
                port($settings.values.customReflector.port)
            }
            SwiftUI.Section("D-STAR reflector (DExtra)") {
                LabeledContent("Name") { TextField(text: $settings.values.dstarReflector) { Text(verbatim: "XRF000") }.multilineTextAlignment(.trailing).textInputAutocapitalization(.characters).autocorrectionDisabled() }
                host("Address", $settings.values.dstarHost.host)
                port($settings.values.dstarHost.port)
                Picker("Module", selection: $settings.values.dstarModule) { ForEach((65...90).map { String(UnicodeScalar($0)) }, id: \.self) { Text(verbatim: $0) } }
            }

            SwiftUI.Section {
                NavigationLink("Terms of use") { TermsView() }.accessibilityIdentifier("terms-link")
                Button("Report or block a station") { openStationMenu(.typed) }.accessibilityIdentifier("report-station")
                NavigationLink("Blocked stations") { BlockedView() }.accessibilityIdentifier("blocked-link")
            } header: { Text("Safety on the air") } footer: { Text("Blocking works on this device only. It does not remove anyone from a radio network.") }

            SwiftUI.Section("Privacy and licence") {
                NavigationLink("Zero Data Collection Privacy Manifesto") { PrivacyView() }.accessibilityIdentifier("privacy-link")
                NavigationLink("Open source licence (GPLv3)") { LicenceView() }.accessibilityIdentifier("licence-link")
                Link("Source code", destination: URL(string: "https://github.com/meltemiapps/kymata-digital")!)
                Link("Support", destination: URL(string: "https://meltemiapps.co.uk")!)
                LabeledContent("Version", value: "\(Bundle.main.version) (\(Bundle.main.build))")
            }
            SwiftUI.Section {
                Button("Erase everything on this device", role: .destructive) { confirmsErase = true }.accessibilityIdentifier("erase")
                    .confirmationDialog("Erase your settings, saved keys and logbook?", isPresented: $confirmsErase, titleVisibility: .visible) {
                        Button("Erase everything", role: .destructive, action: erase)
                    } message: { Text("This cannot be undone. Export your logbook first if you want to keep it.") }
            }
        }
        .scrollContentBackground(.hidden).screen()
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
    }

    private func erase() {
        radio.disconnect(); network.disconnectRemote()
        try? context.delete(model: QSO.self); try? context.save()
        settings.eraseAll()
    }
    private func digits(_ text: Binding<String>, _ count: Int) -> Binding<String> {
        Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.filter { $0.isASCII && $0.isNumber }.prefix(count)) })
    }
    private func host(_ title: LocalizedStringKey, _ text: Binding<String>, prompt: String = "host") -> some View {
        TextField(title, text: Binding(get: { text.wrappedValue }, set: { text.wrappedValue = $0.trimmingCharacters(in: .whitespacesAndNewlines) }), prompt: Text(verbatim: prompt))
            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            .named(title)
    }
    private func port(_ value: Binding<UInt16>) -> some View {
        LabeledContent("Port") {
            TextField(text: Binding(get: { String(value.wrappedValue) }, set: { value.wrappedValue = UInt16($0.filter(\.isNumber)) ?? 0 })) { Text("Port") }
                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
        }
    }
}

extension View {
    /// Names a field beside its value, like the other rows. The row keeps its height while typing.
    func named(_ title: LocalizedStringKey) -> some View {
        LabeledContent { multilineTextAlignment(.trailing) } label: { Text(title).accessibilityHidden(true) }
    }
}

/// Stores the tidy callsign at once, but rewrites the visible text only when typing ends.
/// Rewriting it between keystrokes loses letters typed in the meantime.
struct CallsignField: View {
    @Binding var call: String
    var ended: () -> Void = {}
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField("Callsign", text: $text, prompt: Text(verbatim: "N0CALL")).focused($focused)
            .textInputAutocapitalization(.characters).autocorrectionDisabled()
            .onAppear { text = call }
            .onChange(of: text) { _, new in call = Callsign.normalize(new) }
            .onChange(of: call) { _, new in if !focused { text = new } }
            .onChange(of: focused) { _, now in
                guard !now else { return }
                // One turn later, so that a letter typed just before Return has reached `text`.
                Task { text = Callsign.normalize(text); call = text; ended() }
            }
    }
}

/// Saves to the keychain when editing ends. A stored secret is never shown again.
struct SecretField: View {
    let title: LocalizedStringKey, secret: OperatorSettings.Secret
    @Environment(OperatorSettings.self) private var settings
    @State private var text = ""
    @State private var failed = false
    @FocusState private var focused: Bool
    init(_ title: LocalizedStringKey, secret: OperatorSettings.Secret) { self.title = title; self.secret = secret }

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                SecureField(title, text: $text).focused($focused).onSubmit(save).textContentType(.none).accessibilityIdentifier(secret.rawValue)
                if settings.savedSecrets.contains(secret), text.isEmpty {
                    Label("Saved", systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(Color.accent)
                    Button("Remove", systemImage: "trash", role: .destructive) { try? settings.store("", as: secret) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            if failed { Text("The keychain did not accept this. Unlock the device and try again.").font(.footnote).foregroundStyle(.red) }
        }
        .onChange(of: focused) { _, now in if !now { save() } }
        .onDisappear(perform: save)
    }
    private func save() {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        do { try settings.store(value, as: secret); text = ""; failed = false } catch { failed = true }
    }
}

struct PrivacyView: View {
    private let points: [(String, LocalizedStringResource)] = [
        ("hand.raised.fill", "No analytics, no tracking, no advertising, no crash reporting and no accounts. The app has no server of its own."),
        ("iphone", "Your callsign, IDs, settings and logbook stay on this device. Keys and passwords stay in its keychain."),
        ("antenna.radiowaves.left.and.right", "When you connect, the app talks straight to the reflector, BrandMeister server or hotspot you chose. They see your internet address, and your callsign or DMR ID when you identify yourself."),
        ("waveform", "Amateur radio is public. Anyone may hear, log or record what you transmit, and networks publish who was heard."),
        ("mic.fill", "The microphone is on only while you hold the talk key. Nothing is recorded."),
        ("flag.fill", "If you report a station, your own email app sends the report to Meltemi Apps. We see what you write and your email address, and use them only to deal with the report."),
        ("trash.fill", "Erase everything at any time from Settings. Deleting the app removes your settings and logbook too."),
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("We collect nothing").font(.title.bold()).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                ForEach(points, id: \.0) { symbol, text in
                    Label { Text(text).foregroundStyle(Color.ink) } icon: { Image(systemName: symbol).foregroundStyle(Color.accent).frame(width: 28) }.card()
                }
            }.padding(20).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .screen().navigationTitle("Privacy").navigationBarTitleDisplayMode(.inline)
    }
}

struct LicenceView: View {
    @State private var paragraphs: [String] = []
    private static func load(_ name: String) -> [String] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"), let s = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return s.components(separatedBy: "\n\n")
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("Kymata Digital is free software. You may use, study, share and change it under the GNU General Public License, version 3 or later. It comes with no warranty.")
                Text("Copyright © 2026 Meltemi Apps. Please keep this notice and offer the source code with any copy you share.")
                Text("M17 voice uses Codec2 by David Rowe and contributors, under the GNU Lesser General Public License 2.1.")
                Text("This app is independent. DMR, D-STAR, YSF, NXDN, AMBE, BrandMeister, MMDVM, Pi-Star, ThumbDV and DVMEGA are names or trademarks of their owners, used only to say what the app works with.")
                Divider()
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { Text(verbatim: $1).font(.footnote.monospaced()) }
            }
            .foregroundStyle(Color.ink).card().padding(20).frame(maxWidth: 820).frame(maxWidth: .infinity)
        }
        .screen().navigationTitle("Licence").navigationBarTitleDisplayMode(.inline)
        .task { paragraphs = Self.load("GPL-3.0") + Self.load("AppStorePermission") + Self.load("LGPL-2.1") }
    }
}
