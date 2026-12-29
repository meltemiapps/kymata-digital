// SPDX-License-Identifier: GPL-3.0-or-later
import KymataCore
import SwiftData
import SwiftUI

struct LogbookView: View {
    enum Page: Hashable { case log, heard, hotspot }
    @Environment(OperatorSettings.self) private var settings
    @Query(sort: \QSO.start, order: .reverse) private var contacts: [QSO]
    @Environment(\.modelContext) private var context
    @State private var page = Page.log
    @State private var search = ""
    @State private var mode: RadioMode?
    @State private var editing: QSO?

    private var shown: [QSO] { contacts.filter { $0.matches(search) && (mode == nil || $0.mode == mode) } }

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $page) { Text("Logbook").tag(Page.log); Text("Last heard").tag(Page.heard); Text("My hotspot").tag(Page.hotspot) }
                .pickerStyle(.segmented).padding(.horizontal, 20).padding(.vertical, 8).frame(maxWidth: 520)
                .accessibilityIdentifier("log-page")
            switch page {
            case .log: log
            case .heard: HeardList()
            case .hotspot:
                ScrollView { HotspotDashboard(limit: 20).padding(20).frame(maxWidth: 720).frame(maxWidth: .infinity) }
                    .scrollDismissesKeyboard(.interactively)
            }
        }
        .screen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { ContactEditor(qso: $0) }
    }

    private var title: LocalizedStringKey {
        switch page { case .log: "Logbook"; case .heard: "Last heard"; case .hotspot: "My hotspot" }
    }

    private var log: some View {
        List {
            ForEach(shown) { q in
                Button { editing = q } label: { ContactRow(qso: q) }.listRowBackground(Color.surface)
            }
            .onDelete { i in i.map { shown[$0] }.forEach(context.delete) }
        }
        .scrollContentBackground(.hidden)
        .searchable(text: $search, prompt: "Search")
        .overlay {
            if contacts.isEmpty {
                ContentUnavailableView("No contacts yet", systemImage: "book.closed", description: Text("Tap 73 before your last over and the contact is saved when you let go."))
            } else if shown.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .toolbar {
            ToolbarItem { Button("Add contact", systemImage: "plus", action: add).accessibilityIdentifier("add-contact") }
            ToolbarItem {
                Menu("Filter", systemImage: mode == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                    Picker("Mode", selection: $mode) {
                        Text("All modes").tag(RadioMode?.none)
                        ForEach(RadioMode.allCases) { Text(verbatim: $0.shortName).tag(RadioMode?.some($0)) }
                    }
                }
            }
            ToolbarItem {
                ShareLink(item: ADIFFile(records: shown.reversed().map(\.record), version: Bundle.main.version), preview: SharePreview("Kymata Digital log (ADIF)")) {
                    Label("Export ADIF", systemImage: "square.and.arrow.up")
                }
                .disabled(shown.isEmpty).accessibilityIdentifier("export-adif")
            }
        }
    }
    private func add() {
        let q = QSO(call: "", stationCallsign: Callsign.normalize(settings.values.callsign), mode: settings.values.mode, talkgroup: "", start: .now, end: .now)
        editing = q
    }
}

struct ContactRow: View {
    let qso: QSO
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: qso.call.isEmpty ? "?" : qso.call).font(.headline).foregroundStyle(Color.ink)
                if !qso.name.isEmpty { Text(verbatim: qso.name).foregroundStyle(Color.inkSoft) }
                Spacer()
                Text(verbatim: qso.mode.shortName).font(.footnote.weight(.semibold)).foregroundStyle(Color.accent)
            }
            HStack {
                Text(qso.start, format: .dateTime.day().month().year().hour().minute())
                Spacer()
                Text(verbatim: qso.talkgroup)
            }.font(.subheadline).foregroundStyle(Color.inkSoft)
        }
        .padding(.vertical, 2).contentShape(.rect)
    }
}

struct ContactEditor: View {
    @Bindable var qso: QSO
    /// A contact that has not been saved yet belongs to no context.
    @State private var isNew: Bool
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    init(qso: QSO) { self.qso = qso; _isNew = State(initialValue: qso.modelContext == nil) }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section("Station") {
                    CallsignField(call: $qso.call).accessibilityIdentifier("contact-call").named("Callsign")
                    TextField("Name", text: $qso.name)
                }
                SwiftUI.Section("Contact") {
                    Picker("Mode", selection: Binding(get: { qso.mode }, set: { qso.mode = $0 })) { ForEach(RadioMode.allCases) { Text(verbatim: $0.shortName).tag($0) } }
                    TextField("Talkgroup or reflector", text: $qso.talkgroup)
                    DatePicker("Start", selection: $qso.start)
                    DatePicker("End", selection: $qso.end, in: qso.start...)
                    LabeledContent("Report sent") { TextField("59", text: $qso.rstSent).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation) }
                    LabeledContent("Report received") { TextField("59", text: $qso.rstReceived).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation) }
                }
                SwiftUI.Section("Notes") { TextField("Notes", text: $qso.comment, axis: .vertical).lineLimit(2...6) }
            }
            .navigationTitle(isNew ? "New contact" : "Contact").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isNew { ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Save" : "Done") {
                        if qso.end < qso.start { qso.end = qso.start }
                        if isNew { context.insert(qso) }
                        try? context.save(); dismiss()
                    }
                    .disabled(qso.call.isEmpty).accessibilityIdentifier("contact-save")
                }
            }
        }
    }
}

// MARK: - Last heard

struct HeardList: View {
    @Environment(NetworkModel.self) private var network
    @Environment(OperatorSettings.self) private var settings
    private var visible: [HeardCall] { network.calls.filter { !settings.isBlocked($0.callsign, id: $0.sourceID) } }

    var body: some View {
        VStack(spacing: 0) {
            ChipRow {
                GlassChip(isOn: network.feedTalkgroup == nil) { network.startFeed(talkgroup: nil) } label: { Text("All") }
                ForEach(settings.talkgroups) { tg in
                    GlassChip(isOn: network.feedTalkgroup == tg.id) { network.startFeed(talkgroup: tg.id) } label: { Text(verbatim: "TG \(tg.id)") }
                }
            }.padding(.horizontal, 20)
            List(visible) { HeardRow(call: $0).listRowBackground(Color.surface) }
                .scrollContentBackground(.hidden)
                .overlay { FeedPlaceholder(isEmpty: visible.isEmpty) }
        }
        .onAppear { network.startFeed(talkgroup: network.feedTalkgroup) }
        .onDisappear { network.stopFeed() }
        .accessibilityIdentifier("heard-list")
    }
}

/// On iPad the feed for the selected talkgroup runs beside the radio.
struct HeardColumn: View {
    @Environment(NetworkModel.self) private var network
    @Environment(OperatorSettings.self) private var settings
    private var visible: [HeardCall] { network.calls.filter { !settings.isBlocked($0.callsign, id: $0.sourceID) } }
    var body: some View {
        VStack(spacing: 10) {
            SectionTitle("Last heard on TG \(String(settings.values.talkgroup))").padding(.horizontal, 20).padding(.top, 20)
            List(visible) { HeardRow(call: $0).listRowBackground(Color.surface) }
                .scrollContentBackground(.hidden).overlay { FeedPlaceholder(isEmpty: visible.isEmpty) }
        }
        .onAppear { network.startFeed(talkgroup: settings.values.talkgroup) }
        .onDisappear { network.stopFeed() }
    }
}

struct FeedPlaceholder: View {
    let isEmpty: Bool
    @Environment(NetworkModel.self) private var network
    var body: some View {
        if isEmpty {
            switch network.feed {
            case .connecting: ProgressView("Connecting...")
            case .offline: ContentUnavailableView("Last heard is offline", systemImage: "wifi.slash", description: Text("Trying again shortly."))
            case .live, .off: ContentUnavailableView("Quiet for now", systemImage: "waveform", description: Text("Calls appear here as they happen."))
            }
        }
    }
}

struct HeardRow: View {
    let call: HeardCall
    var body: some View {
        HStack(spacing: 6) {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: call.callsign).font(.headline).foregroundStyle(Color.ink)
                Text(verbatim: call.name).foregroundStyle(Color.inkSoft).lineLimit(1)
                Spacer()
                if let d = call.duration { Text(Duration.seconds(d), format: .units(allowed: [.minutes, .seconds], width: .narrow)).monospacedDigit().foregroundStyle(Color.inkSoft) }
                else { Label("Talking", systemImage: "waveform").font(.footnote.weight(.semibold)).foregroundStyle(Color.accent) }
            }
            HStack {
                Text(verbatim: call.talkgroupName.isEmpty ? "TG \(call.talkgroup)" : "TG \(call.talkgroup) \(call.talkgroupName)").lineLimit(1)
                Spacer()
                Text(call.start, format: .dateTime.hour().minute())
            }.font(.subheadline).foregroundStyle(Color.inkSoft)
        }
        .accessibilityElement(children: .combine)
            StationMenuButton(station: Station(call: call.callsign, dmrID: call.sourceID, channel: "DMR TG \(call.talkgroup)"))
        }
    }
}
