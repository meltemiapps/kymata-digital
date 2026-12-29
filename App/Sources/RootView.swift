// SPDX-License-Identifier: GPL-3.0-or-later
import KymataCore
import SwiftData
import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case radio, academy, log, settings
    var id: String { rawValue }
    var title: LocalizedStringResource {
        switch self { case .radio: "Transceiver"; case .academy: "Academy"; case .log: "Logbook"; case .settings: "Settings" }
    }
    var symbol: String {
        switch self {
        case .radio: "antenna.radiowaves.left.and.right"; case .academy: "graduationcap"; case .log: "book.closed"; case .settings: "gearshape"
        }
    }
    @MainActor @ViewBuilder var screen: some View {
        switch self { case .radio: TransceiverView(); case .academy: AcademyView(); case .log: LogbookView(); case .settings: SettingsView() }
    }
}

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(RadioModel.self) private var radio
    @State private var section = Section.radio
    @State private var loggedCall: String?
    @State private var station: Station?

    var body: some View {
        Group {
            if width == .regular {
                NavigationSplitView {
                    List(Section.allCases, selection: Binding<Section?>(get: { section }, set: { if let s = $0 { section = s } })) { s in
                        Label { Text(s.title) } icon: { Image(systemName: s.symbol) }
                            .tag(s).accessibilityIdentifier("tab-\(s.rawValue)")
                    }
                    .navigationTitle("Kymata Digital")
                    .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 300)
                } detail: {
                    NavigationStack { section.screen }.id(section)
                }
            } else {
                TabView(selection: $section) {
                    ForEach(Section.allCases) { s in
                        Tab(value: s) { NavigationStack { s.screen } } label: { Label { Text(s.title) } icon: { Image(systemName: s.symbol) } }
                            .accessibilityIdentifier("tab-\(s.rawValue)")
                    }
                }
            }
        }
        .onChange(of: radio.finishedContact) { _, contact in
            guard let contact else { return }
            context.insert(contact)
            try? context.save()
            radio.finishedContact = nil
            loggedCall = contact.call
        }
        .overlay(alignment: .top) {
            if let loggedCall {
                Label { loggedCall.isEmpty ? Text("Saved to your logbook. Add the other callsign there.") : Text("Saved \(loggedCall) to your logbook. 73!") }
                    icon: { Image(systemName: "checkmark.circle.fill") }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(Color.deepAegean, in: .rect(cornerRadius: 20, style: .continuous))
                    .padding(.horizontal, 20).padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .accessibilityIdentifier("logged-banner")
                    .task(id: loggedCall) { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { self.loggedCall = nil } }
            }
        }
        .animation(.snappy, value: loggedCall)
        .environment(\.openStationMenu) { station = $0 }
        .sheet(item: $station) { StationSheet(station: $0) }
        .sheet(isPresented: Binding(get: { radio.termsNeeded }, set: { radio.termsNeeded = $0 })) { TermsSheet() }
        // The key must never stay down when the operator cannot see it.
        .onChange(of: phase) { _, new in if new != .active { radio.releaseKey() } }
    }
}
