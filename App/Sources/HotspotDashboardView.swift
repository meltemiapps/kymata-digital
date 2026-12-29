// SPDX-License-Identifier: GPL-3.0-or-later
import KymataCore
import SwiftUI

/// What the operator's own Pi-Star or WPSD hotspot is doing, read from its web dashboard on the local network.
struct HotspotDashboard: View {
    /// The transceiver shows the newest few calls; the Logbook page shows them all.
    var limit = 20
    @Environment(OperatorSettings.self) private var settings
    @Environment(NetworkModel.self) private var network

    var body: some View {
        VStack(spacing: 14) {
            if settings.values.hotspot.host.isEmpty {
                HotspotAddressCard()
            } else {
                statusCard
                if !heard.isEmpty { heardCard }
            }
        }
        .onAppear { network.watchDashboard() }
        .onDisappear { network.unwatchDashboard() }
        .onChange(of: settings.savedSecrets) { network.restartDashboard() }
        .onChange(of: settings.values.hotspot.host) { network.restartDashboard() }
        .onChange(of: settings.values.hotspot.kind) { network.restartDashboard() }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("My hotspot")
                Spacer()
                Button("Change") { network.forgetHotspot() }.font(.subheadline).accessibilityIdentifier("hotspot-change")
            }
            Text(verbatim: "\((settings.values.hotspot.kind ?? .piStar).name) · \(settings.values.hotspot.host)").font(.footnote).foregroundStyle(Color.inkSoft)
            if (settings.values.hotspot.kind ?? .piStar).needsPassword && !settings.savedSecrets.contains(.openSpotPassword) || network.dashboard == .failed(.wrongPassword) {
                SecretField("openSPOT password", secret: .openSpotPassword)
                    .padding(10).background(Color.canvas, in: .rect(cornerRadius: 12))
            }
            switch network.dashboard {
            case .off, .connecting:
                if network.hotspotStatus == nil { ProgressView("Connecting...").frame(maxWidth: .infinity) }
            case .live: EmptyView()
            case .failed(let e):
                Label(e.message(settings.values.hotspot.host), systemImage: "wifi.exclamationmark")
                    .font(.subheadline).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hotspot-problem")
            }
            if let s = network.hotspotStatus {
                Group { if s.isIdle { Text("Ready") } else { Text(verbatim: s.state) } }
                    .font(.title3.weight(.semibold)).foregroundStyle(Color.ink)
                    .accessibilityIdentifier("hotspot-state")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { facts(s) }
                    VStack(alignment: .leading, spacing: 4) { facts(s) }
                }
                .font(.subheadline).foregroundStyle(Color.inkSoft)
            } else if network.dashboard == .live {
                Text("Connected").font(.title3.weight(.semibold)).foregroundStyle(Color.ink)
            }
            if network.dashboard == .live && network.hotspotStatus == nil && network.hotspotHeard.isEmpty {
                Text("The hotspot answered, but the app can't read its page yet. Tap Send a report and send it to us, and we'll add your hotspot.")
                    .font(.subheadline).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hotspot-unread")
            }
            ShareLink(item: report, preview: SharePreview("Kymata Digital hotspot report")) {
                Label("Send a report", systemImage: "doc.text.magnifyingglass").font(.subheadline)
            }
            .accessibilityIdentifier("hotspot-report")
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }

    private var report: HotspotReportFile {
        let kind = settings.values.hotspot.kind ?? .piStar
        return HotspotReportFile(kind: kind, host: settings.values.hotspot.host,
                                 password: kind.needsPassword ? settings.secret(.openSpotPassword) : "", app: Bundle.main.version)
    }

    @ViewBuilder private func facts(_ s: HotspotStatus) -> some View {
        if let tx = s.tx { Text("Frequency \(Self.mhz(tx))") }
        if let cc = s.colorCode { Text("Color code \(cc)") }
        if let id = s.dmrID { Text("ID \(id)") }
        if let m = s.master { Text("Linked to \(m)") }
    }

    /// "438.800000 MHz" reads better as "438.800 MHz".
    static func mhz(_ s: String) -> String {
        guard let v = Double(s.replacingOccurrences(of: "MHz", with: "").trimmingCharacters(in: .whitespaces)) else { return s }
        return String(format: "%.3f MHz", v)
    }

    private var heard: [HotspotHeard] { network.hotspotHeard.filter { !settings.isBlocked($0.callsign, id: nil) } }
    private var heardCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Heard by my hotspot")
            ForEach(heard.prefix(limit)) { h in
                HotspotHeardRow(heard: h)
                if h.id != heard.prefix(limit).last?.id { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
        .accessibilityIdentifier("hotspot-heard")
    }
}

struct HotspotHeardRow: View {
    let heard: HotspotHeard
    var body: some View {
        HStack(spacing: 6) {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: heard.callsign).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                Text(verbatim: "\(heard.target) · \(heard.mode)").font(.subheadline).foregroundStyle(Color.inkSoft)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if heard.isLive {
                    Label("Talking", systemImage: "waveform").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accent)
                } else if heard.isData {
                    Text("Data").font(.subheadline).foregroundStyle(Color.inkSoft)
                } else if let d = heard.duration {
                    Text(verbatim: "\(Int(d.rounded())) s").font(.subheadline).foregroundStyle(Color.inkSoft)
                }
                Text(heard.isRF ? "From your radio" : "From the network").font(.caption).foregroundStyle(Color.inkSoft)
            }
        }
        .accessibilityElement(children: .combine)
            StationMenuButton(station: Station(call: heard.callsign, dmrID: nil, channel: "\(heard.mode) \(heard.target)"))
        }
    }
}

/// Shown until a hotspot is chosen: find it on the Wi-Fi, or type its address.
struct HotspotAddressCard: View {
    @Environment(NetworkModel.self) private var network
    @State private var address = ""
    @State private var typing = false
    @State private var checking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("My hotspot")
            Text("See what your hotspot is hearing. Keep this phone on the same Wi-Fi as the hotspot, then tap Find my hotspot. If iPhone asks to find devices on your local network, tap Allow.")
                .font(.subheadline).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
            Button { network.findHotspots() } label: {
                Label(network.isScanning ? "Looking..." : "Find my hotspot", systemImage: "magnifyingglass").frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.borderedProminent).tint(.deepAegean).disabled(network.isScanning)
            .accessibilityIdentifier("hotspot-find")
            if network.isScanning { ProgressView(value: network.scanProgress).tint(.midAegean) }
            ForEach(network.found) { h in
                HStack(spacing: 12) {
                    Image(systemName: "antenna.radiowaves.left.and.right").foregroundStyle(Color.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: [h.kind.name, h.callsign].compactMap(\.self).joined(separator: " · ")).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                        Text(verbatim: h.host).font(.subheadline).foregroundStyle(Color.inkSoft)
                    }
                    Spacer(minLength: 8)
                    Button("Connect") { network.choose(h) }.buttonStyle(.bordered).accessibilityIdentifier("found-\(h.host)")
                }
                .padding(12).background(Color.canvas, in: .rect(cornerRadius: 14))
            }
            if !network.isScanning && network.scanProgress >= 1 && network.found.isEmpty {
                Text("No hotspot answered. Check the phone is on the hotspot's Wi-Fi, not mobile data, or type its address below.")
                    .font(.subheadline).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hotspot-none")
            }
            Button { withAnimation { typing.toggle() } } label: {
                Label("Type the address instead", systemImage: typing ? "chevron.down" : "chevron.forward").font(.subheadline)
            }
            .accessibilityIdentifier("hotspot-type")
            if typing {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("Hotspot address", text: $address, prompt: Text(verbatim: "192.168.1.50"))
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.done).onSubmit(save)
                            .padding(10).background(Color.canvas, in: .rect(cornerRadius: 12))
                            .accessibilityIdentifier("dashboard-address")
                        Button("Connect", action: save).buttonStyle(.borderedProminent).tint(.deepAegean)
                            .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || checking)
                            .accessibilityIdentifier("dashboard-connect")
                    }
                    Text("Most hotspots show their address on their own screen. Your router's list of devices shows it too.")
                        .font(.footnote).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 18) {
                if let lesson = Lesson.all.first(where: { $0.id == "hotspot" }) {
                    NavigationLink { LessonView(lesson: lesson) } label: { Label("How it works", systemImage: "questionmark.circle") }
                        .accessibilityIdentifier("hotspot-lesson-link")
                }
                NavigationLink { SupportedHotspotsView() } label: { Label("Which hotspots work", systemImage: "list.bullet") }
                    .accessibilityIdentifier("hotspot-supported-link")
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
        .onDisappear { network.stopFinding() }
    }
    private func save() {
        let a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty else { return }
        checking = true
        Task { await network.use(address: a); checking = false }
    }
}

struct SupportedHotspotsView: View {
    private struct Entry: Identifiable { let name: String; let detail: LocalizedStringResource; var id: String { name } }
    private let works = [
        Entry(name: "Pi-Star", detail: "Read from its dashboard. Nothing to turn on."),
        Entry(name: "WPSD", detail: "Read from its dashboard. Nothing to turn on."),
        Entry(name: "openSPOT", detail: "Read through SharkRF's published interface. Needs the password you use for its web page."),
    ]
    private let boards = "ZUMspot, Jumbospot, MMDVM_HS, DVMEGA, Nano hotSPOT, SkyBridge"
    private let not = [
        Entry(name: "DV4mini", detail: "Run from a program on a computer. There is nothing on the network to read."),
        Entry(name: "BlueDV, DroidStar", detail: "Programs on a computer or phone. Use their own screen."),
        Entry(name: "Other dashboards", detail: "A hotspot without a Pi-Star, WPSD or openSPOT web page can't be read yet."),
    ]
    var body: some View {
        List {
            SwiftUI.Section {
                ForEach(works) { row($0, "checkmark.circle.fill", Color.accent) }
            } header: { Text("Works") } footer: { Text("This includes any hotspot board running Pi-Star or WPSD, such as \(boards).") }
            SwiftUI.Section("Not supported") { ForEach(not) { row($0, "xmark.circle", Color.inkSoft) } }
            SwiftUI.Section {
                Text("In every case the app only reads. It never changes your hotspot, and sound stays on your radio.").foregroundStyle(Color.inkSoft)
            }
        }
        .scrollContentBackground(.hidden).screen()
        .navigationTitle("Which hotspots work").navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ e: Entry, _ symbol: String, _ tint: Color) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: e.name).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                Text(e.detail).font(.subheadline).foregroundStyle(Color.inkSoft)
            }
        } icon: { Image(systemName: symbol).foregroundStyle(tint) }
        .listRowBackground(Color.surface)
    }
}

extension DashboardError {
    func message(_ host: String) -> LocalizedStringResource {
        switch self {
        case .badAddress: "Type only the address, such as 192.168.1.50 or pi-star.local."
        case .unreachable: "Can't reach \(host). Check that this phone is on the same Wi-Fi as the hotspot, and that Local Network is on for Kymata Digital in the Settings app under Privacy & Security."
        case .notADashboard: "\(host) answered, but it isn't a hotspot the app can read. Check the address on the hotspot's screen, or tap Change to look for it."
        case .needsPassword: "Type the password you use for this openSPOT's web page."
        case .wrongPassword: "The openSPOT didn't accept that password. Type it again."
        }
    }
}

/// Gathered only when the operator shares it, so it shows the hotspot as it is at that moment.
struct HotspotReportFile: Transferable {
    let kind: HotspotKind, host: String, password: String, app: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { r in
            Data(await HotspotReport.make(kind: r.kind, host: r.host, password: r.password, app: r.app).utf8)
        }
        .suggestedFileName("Kymata hotspot report.txt")
    }
}
