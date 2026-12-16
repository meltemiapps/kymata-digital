// SPDX-License-Identifier: GPL-3.0-or-later
import KymataCore
import SafariServices
import SwiftUI

/// The two ways to hear DMR on the phone: BrandMeister's own player, or the operator's AMBE chip for listening and talking.
struct DMRListenCard: View {
    @Environment(OperatorSettings.self) private var settings
    @State private var listening = false

    private var hoseline: URL {
        URL(string: "https://hose.brandmeister.network/?subscribe=\(settings.values.talkgroup)")!
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Listen on this phone")
            Text("Opens BrandMeister's own Hoseline player on this talkgroup. Tap Player, then play. It needs no extra hardware, and it is for listening only.")
                .font(.subheadline).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
            Button { listening = true } label: {
                Label("Listen to TG \(String(settings.values.talkgroup))", systemImage: "headphones").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.deepAegean).accessibilityIdentifier("listen-hoseline")
            Divider()
            if settings.values.vocoder.host.isEmpty {
                Text("To talk as well as listen, the app needs your own AMBE chip, such as a ThumbDV or DVstick 30, on your Wi-Fi.")
                    .font(.subheadline).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            NavigationLink { DMRVoiceSetup() } label: {
                Label(settings.values.vocoder.host.isEmpty ? "Set up talking with AMBE hardware" : "AMBE hardware settings", systemImage: "cpu")
            }
            .accessibilityIdentifier("ambe-setup")
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
        .sheet(isPresented: $listening) { SafariView(url: hoseline).ignoresSafeArea() }
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

/// Finds the AMBE chip and picks the BrandMeister server by itself; the operator only adds the hotspot password.
struct DMRVoiceSetup: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(NetworkModel.self) private var network
    @State private var found: [FoundVocoder] = []
    @State private var progress = 0.0
    @State private var scanning = false
    @State private var scanned = false
    @State private var choosing = false
    @State private var serverProblem = false
    @State private var scan: Task<Void, Never>?

    var body: some View {
        @Bindable var settings = settings
        Form {
            SwiftUI.Section {
                if !settings.values.vocoder.host.isEmpty {
                    Label { Text(verbatim: "\(settings.values.vocoder.host):\(settings.values.vocoder.port)") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accent) }
                        .accessibilityIdentifier("ambe-current")
                }
                Button { find() } label: { Label(scanning ? "Looking..." : "Find my AMBE device", systemImage: "magnifyingglass") }
                    .disabled(scanning).accessibilityIdentifier("ambe-find")
                if scanning { ProgressView(value: progress) }
                ForEach(found, id: \.self) { v in
                    HStack {
                        VStack(alignment: .leading) { Text(verbatim: v.product).font(.headline); Text(verbatim: v.host).font(.footnote).foregroundStyle(Color.inkSoft) }
                        Spacer()
                        Button("Use") { settings.values.vocoder = Endpoint(host: v.host, port: v.port); Haptics.tap() }
                            .buttonStyle(.bordered).accessibilityIdentifier("ambe-use-\(v.host)")
                    }
                }
                if scanned && !scanning && found.isEmpty {
                    Text("No AMBE device answered. Check that AMBEserver is running and that this phone is on the same Wi-Fi, or type its address below.")
                        .font(.footnote).accessibilityIdentifier("ambe-none")
                }
                LabeledContent("AMBEserver address") {
                    TextField(text: $settings.values.vocoder.host) { Text(verbatim: "192.168.1.20") }
                        .multilineTextAlignment(.trailing).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("ambe-address")
                }
            } header: { Text("1. AMBE device") } footer: {
                Text("A ThumbDV, DVstick 30 or DV3000 plugged into a computer on your Wi-Fi that runs AMBEserver, usually on port 2460.")
            }

            SwiftUI.Section {
                if !settings.values.master.host.isEmpty {
                    Label { Text(verbatim: "\(settings.values.master.host):\(settings.values.master.port)") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accent) }
                        .accessibilityIdentifier("master-current")
                }
                Button { chooseServer() } label: { Label(choosing ? "Looking..." : "Choose automatically", systemImage: "wand.and.stars") }
                    .disabled(choosing).accessibilityIdentifier("master-auto")
                if serverProblem { Text("BrandMeister's server list didn't load. Check the internet connection and try again.").font(.footnote) }
            } header: { Text("2. BrandMeister server") } footer: {
                Text("The app picks the server your hotspot already uses, or one in your country.")
            }

            SwiftUI.Section {
                TextField("Hotspot suffix (2 digits)", text: digits($settings.values.hotspotSuffix), prompt: Text(verbatim: "01")).keyboardType(.numberPad)
                    .accessibilityIdentifier("ambe-suffix")
            } header: { Text("3. Hotspot ID") } footer: {
                Text("The app joins BrandMeister as a hotspot of its own. Two digits after your DMR ID keep it apart from your Pi-Star. 01 is a good choice if your hotspot uses none.")
            }

            SwiftUI.Section {
                SecretField("Hotspot password", secret: .hotspotPassword)
                Link(destination: URL(string: "https://brandmeister.network/")!) { Label("Open BrandMeister", systemImage: "safari") }
            } header: { Text("4. Hotspot password") } footer: {
                Text("Sign in to BrandMeister, open SelfCare and set a hotspot security password. Type the same one here. It is kept in this phone's keychain.")
            }

            SwiftUI.Section {
                Label(ready ? "Ready. Go back and tap Connect." : "Finish the steps above.", systemImage: ready ? "checkmark.seal.fill" : "circle.dashed")
                    .accessibilityIdentifier("ambe-ready")
                if let lesson = Lesson.all.first(where: { $0.id == "dmr-voice" }) {
                    NavigationLink { LessonView(lesson: lesson) } label: { Text("Step-by-step help") }
                }
            }
        }
        .scrollContentBackground(.hidden).screen()
        .navigationTitle("Talk on DMR")
        .onAppear { if settings.values.hotspotSuffix.isEmpty { settings.values.hotspotSuffix = "01" } }
        .onDisappear { scan?.cancel() }
    }

    private var ready: Bool {
        !settings.values.vocoder.host.isEmpty && !settings.values.master.host.isEmpty && settings.savedSecrets.contains(.hotspotPassword)
    }

    private func digits(_ b: Binding<String>) -> Binding<String> {
        Binding(get: { b.wrappedValue }, set: { b.wrappedValue = String($0.filter(\.isNumber).prefix(2)) })
    }

    private func find() {
        scan?.cancel(); found = []; progress = 0; scanning = true
        if CommandLine.arguments.contains("-uitest") {
            found = [FoundVocoder(host: "192.168.7.40", port: 2460, product: "AMBE3000R")]
            progress = 1; scanning = false; scanned = true; return
        }
        scan = Task {
            await AMBEFinder.scan(extra: settings.values.vocoder.host.isEmpty ? [] : [settings.values.vocoder.host],
                                  progress: { p in Task { @MainActor in progress = p } },
                                  found: { v in Task { @MainActor in if !found.contains(v) { found.append(v) } } })
            scanning = false; scanned = true
            if found.count == 1, settings.values.vocoder.host.isEmpty { settings.values.vocoder = Endpoint(host: found[0].host, port: found[0].port) }
        }
    }

    private func chooseServer() {
        choosing = true; serverProblem = false
        if CommandLine.arguments.contains("-uitest") {
            settings.values.master = Endpoint(host: "81.150.10.62", port: BrandMeisterMaster.homebrewPort); choosing = false; return
        }
        Task {
            defer { choosing = false }
            guard let list = try? await BrandMeisterMaster.list(),
                  let m = BrandMeisterMaster.pick(from: list, hotspotMaster: network.hotspotStatus?.master, region: Locale.current.region?.identifier)
            else { serverProblem = true; return }
            settings.values.master = Endpoint(host: m.address, port: BrandMeisterMaster.homebrewPort)
        }
    }
}
