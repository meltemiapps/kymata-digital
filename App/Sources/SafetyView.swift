// SPDX-License-Identifier: GPL-3.0-or-later
import KymataCore
import SwiftUI

/// Someone heard on a network. An empty call and no ID lets the operator type one.
struct Station: Identifiable, Equatable {
    var call: String, dmrID: Int?, channel: String
    var id: String { "\(call)|\(dmrID.map(String.init) ?? "")|\(channel)" }
    static let typed = Station(call: "", dmrID: nil, channel: "")
}

extension EnvironmentValues {
    /// Opens the sheet that reports or blocks a station.
    @Entry var openStationMenu: (Station) -> Void = { _ in }
}

/// The small button at the end of a row of heard stations.
struct StationMenuButton: View {
    let station: Station
    @Environment(\.openStationMenu) private var open
    var body: some View {
        Button { open(station) } label: { Image(systemName: "ellipsis.circle").font(.body).foregroundStyle(Color.inkSoft).frame(minWidth: 30, minHeight: 30) }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Report or block \(station.call)"))
            .accessibilityIdentifier("station-menu-\(station.call)")
    }
}

// MARK: Terms

struct TermsText: View {
    private let points: [(String, LocalizedStringResource)] = [
        ("globe", "You speak in public. Anyone on the network may hear, log or record you. Meltemi Apps does not run these networks and does not check what people say on them."),
        ("checkmark.seal", "Transmit only if you hold an amateur radio licence. Use your own callsign and follow the rules of your country and of the network."),
        ("speaker.slash", "Never transmit threats, harassment or hate, sexual content or swearing, anything that harms or exploits children, calls to violence, crime or self-harm, or other people's private details."),
        ("exclamationmark.octagon", "Never jam a channel, use a false callsign, send false distress calls, or broadcast music or advertising. Network operators and licensing authorities can act against people who do."),
        ("flag", "You can report any station to Meltemi Apps. We read reports and may pass them to the people who run the network. We cannot remove anyone from a network ourselves."),
        ("nosign", "You can block any station. The app then turns its sound off and hides it on this device. It can still hear you, and other people still hear it."),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(points, id: \.0) { symbol, text in
                Label { Text(text).foregroundStyle(Color.ink) } icon: { Image(systemName: symbol).foregroundStyle(Color.accent).frame(width: 28) }.card()
            }
            Text("These terms are about how you use live networks. They take nothing away from your rights under the GPLv3 licence.")
                .font(.footnote).foregroundStyle(Color.inkSoft)
        }
    }
}

/// Shown before the first connection to a live network.
struct TermsSheet: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Please read and accept these terms before you use a live radio network.").font(.headline).foregroundStyle(Color.ink)
                    TermsText()
                }.padding(20).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .screen().navigationTitle("Terms of use").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Accept") { settings.acceptTerms(); dismiss(); radio.connect() }.accessibilityIdentifier("terms-accept")
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

struct TermsView: View {
    var body: some View {
        ScrollView { TermsText().padding(20).frame(maxWidth: 720).frame(maxWidth: .infinity) }
            .screen().navigationTitle("Terms of use").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Report and block

private enum Reason: String, CaseIterable, Identifiable {
    case abuse = "Threats, harassment or hate", sexual = "Sexual content or swearing", child = "Harm to a child"
    case interference = "Jamming, music or advertising", callsign = "False callsign", other = "Something else"
    var id: String { rawValue }
    var title: LocalizedStringResource {
        switch self {
        case .abuse: "Threats, harassment or hate"; case .sexual: "Sexual content or swearing"; case .child: "Harm to a child"
        case .interference: "Jamming, music or advertising"; case .callsign: "False callsign"; case .other: "Something else"
        }
    }
}

struct StationSheet: View {
    let station: Station
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var reason = Reason.abuse
    @State private var noMail = false
    @State private var heardAt = Date.now

    private static let reports = "support@meltemiapps.co.uk"
    private var typing: Bool { station.call.isEmpty && station.dmrID == nil }
    private var target: BlockedStation { typing ? .typed(typed) : .of(station.call, id: station.dmrID) }
    private var name: String { typing ? target.title : String(station.call.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }) }
    private var blocked: BlockedStation? { target.isEmpty ? nil : settings.safety.blocked.first { $0.matches(target.call, id: target.dmrID) } }

    var body: some View {
        NavigationStack {
            Form {
                if typing {
                    SwiftUI.Section {
                        TextField("Callsign or DMR ID", text: $typed, prompt: Text(verbatim: "M0DEMO"))
                            .textInputAutocapitalization(.characters).autocorrectionDisabled().accessibilityIdentifier("station-name")
                    }
                }
                SwiftUI.Section {
                    Picker("Reason", selection: $reason) { ForEach(Reason.allCases) { Text($0.title).tag($0) } }.accessibilityIdentifier("report-reason")
                    Button("Write the report", systemImage: "envelope", action: report).disabled(typing && target.isEmpty).accessibilityIdentifier("report-send")
                } header: { Text("Report") } footer: { Text("Your email app opens with the report filled in. You can change it before you send it to Meltemi Apps.") }
                SwiftUI.Section {
                    if let blocked {
                        Button("Unblock \(blocked.title)", systemImage: "nosign") { settings.unblock(blocked) }.accessibilityIdentifier("unblock")
                    } else {
                        Button(target.isEmpty ? "Block this station" : "Block \(target.title)", systemImage: "nosign", role: .destructive) { radio.block(target) }
                            .disabled(target.isEmpty).accessibilityIdentifier("block")
                    }
                } header: { Text("Block") } footer: {
                    Text(target.isEmpty && !typing ? "This station sent no callsign or ID, so the app cannot block it."
                         : "The app turns the sound of a blocked station off and hides it from the lists. If it changes its callsign, you will hear it again. BrandMeister's Hoseline page plays everyone.")
                }
            }
            .scrollContentBackground(.hidden).screen()
            .navigationTitle(typing ? Text("Station") : Text(verbatim: name)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("station-done") } }
            .alert("No email app", isPresented: $noMail) {
                Button("Copy the report") { UIPasteboard.general.string = "\(Self.reports)\n\n\(subject)\n\n\(text)" }
                Button("OK", role: .cancel) {}
            } message: { Text("Send the report to \(Self.reports) from any email app.") }
        }
        .presentationDetents([.medium, .large])
    }

    private var subject: String { "Kymata Digital: report about \(name)" }
    private var text: String {
        [ "Station: \(name)", target.dmrID.map { "DMR ID: \($0)" }, station.channel.isEmpty ? nil : "Heard on: \(station.channel)",
          "Report time (UTC): \(heardAt.formatted(.iso8601))", "Reason: \(reason.rawValue)",
          "App: Kymata Digital \(Bundle.main.version) for iPhone and iPad", "", "What happened:", "" ].compactMap { $0 }.joined(separator: "\n")
    }
    private func report() {
        var c = URLComponents(); c.scheme = "mailto"; c.path = Self.reports
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: text)]
        guard let url = c.url else { noMail = true; return }
        openURL(url) { accepted in if !accepted { noMail = true } }
    }
}

struct BlockedView: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(\.openStationMenu) private var open
    var body: some View {
        Form {
            SwiftUI.Section {
                if settings.safety.blocked.isEmpty { Text("None").foregroundStyle(Color.inkSoft) }
                ForEach(settings.safety.blocked, id: \.self) { s in
                    HStack {
                        Text(verbatim: s.title)
                        Spacer()
                        Button("Unblock") { settings.unblock(s) }.buttonStyle(.borderless).accessibilityIdentifier("unblock-\(s.title)")
                    }
                }
            } footer: { Text("Blocking works on this device only. It does not remove anyone from a radio network.") }
            SwiftUI.Section { Button("Report or block a station") { open(.typed) }.accessibilityIdentifier("blocked-add") }
        }
        .scrollContentBackground(.hidden).screen()
        .navigationTitle("Blocked stations").navigationBarTitleDisplayMode(.inline)
    }
}
