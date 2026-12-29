// SPDX-License-Identifier: GPL-3.0-or-later
import KymataCore
import SwiftUI

struct TransceiverView: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    @Environment(NetworkModel.self) private var network
    @State private var showsHotspot = false
    @State private var showsCustomTalkgroup = false

    var body: some View {
        GeometryReader { space in
            if space.size.width > 820 {
                HStack(alignment: .top, spacing: 0) {
                    controls
                    HeardColumn().frame(width: min(400, space.size.width * 0.4))
                }
            } else { controls }
        }
        .screen()
        .navigationTitle("Transceiver")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if settings.values.mode == .dmr {
                Button("BrandMeister hotspot", systemImage: "externaldrive.connected.to.line.below") { showsHotspot = true }
            }
        }
        .sheet(isPresented: $showsHotspot) { NavigationStack { BrandMeisterView() } }
        .sheet(isPresented: $showsCustomTalkgroup) { TalkgroupEntry() }
    }

    private var controls: some View {
        ScrollView {
            VStack(spacing: 18) {
                RadioDisplay()
                HeardStationButton()
                ChipRow {
                    ForEach(RadioMode.allCases) { mode in
                        GlassChip(isOn: settings.values.mode == mode) { radio.select(mode: mode) } label: { Text(verbatim: mode.pillTitle) }
                            .accessibilityIdentifier("mode-\(mode.rawValue)")
                    }
                }
                channel
                LicenceGate()
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { PTTDock().padding(.horizontal, 16).padding(.bottom, 10) }
    }

    @ViewBuilder private var channel: some View {
        @Bindable var settings = settings
        switch settings.values.mode {
        case .dmr:
            VStack(spacing: 8) {
                SectionTitle("Talkgroup")
                ChipRow {
                    ForEach(settings.talkgroups) { tg in
                        GlassChip(isOn: settings.values.talkgroup == tg.id) { radio.select(talkgroup: tg.id) } label: {
                            HStack(spacing: 6) { Text(verbatim: "TG \(tg.id)"); Text(LocalizedStringKey(tg.name)).fontWeight(.regular) }
                        }
                        .accessibilityIdentifier("tg-\(tg.id)")
                        .contextMenu {
                            if settings.values.customTalkgroups.contains(tg) {
                                Button("Remove", systemImage: "trash", role: .destructive) { settings.values.customTalkgroups.removeAll { $0 == tg } }
                            }
                        }
                    }
                    GlassChip { showsCustomTalkgroup = true } label: { Label("Other", systemImage: "plus") }
                        .accessibilityIdentifier("tg-custom")
                    GlassChip { radio.select(talkgroup: Talkgroup.disconnect) } label: { Label("TG 4000 Disconnect", systemImage: "phone.down") }
                        .accessibilityIdentifier("tg-4000")
                }
                Text("Key up once to open a talkgroup. TG 4000 closes it again.")
                    .font(.footnote).foregroundStyle(Color.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
                DMRListenCard().padding(.top, 8)
                HotspotDashboard(limit: 5).padding(.top, 8)
            }
        case .m17:
            VStack(spacing: 8) {
                SectionTitle("Reflector")
                ChipRow {
                    ForEach([M17Reflector.echo] + M17Reflector.builtIn + (settings.values.customReflector.host.isEmpty ? [] : [settings.values.customReflector]), id: \.self) { r in
                        GlassChip(isOn: settings.values.reflector.name == r.name) { choose(r) } label: {
                            if r.isEcho { Label("Echo test", systemImage: "arrow.trianglehead.counterclockwise") } else { Text(verbatim: r.name.isEmpty ? r.host : r.name) }
                        }
                        .accessibilityIdentifier("reflector-\(r.name)")
                    }
                }
                if settings.values.reflector.isEcho {
                    Text("Hear yourself back. Nothing leaves this device, so no licence is needed.")
                        .font(.footnote).foregroundStyle(Color.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack {
                        Text("Module").foregroundStyle(Color.ink).accessibilityHidden(true)
                        Spacer()
                        Picker("Module", selection: Binding(get: { settings.values.reflector.module }, set: { radio.disconnect(); settings.values.reflector.module = $0 })) {
                            ForEach((65...90).map { String(UnicodeScalar($0)) }, id: \.self) { Text(verbatim: $0) }
                        }.labelsHidden()
                    }.card(padding: 10)
                }
            }
        case .dstar:
            VStack(spacing: 8) {
                SectionTitle("Reflector")
                HStack {
                    if settings.values.dstarReflector.isEmpty { Text("None set").foregroundStyle(Color.inkSoft) }
                    else { Text(verbatim: radio.channelName).font(.title3.weight(.semibold)).foregroundStyle(Color.ink) }
                    Spacer()
                    NavigationLink("Edit") { SettingsView() }
                }.card()
            }
        case .ysf, .nxdn: HotspotPanel(mode: settings.values.mode)
        }
    }
    private func choose(_ r: M17Reflector) {
        guard settings.values.reflector.name != r.name else { return }
        radio.disconnect(); settings.values.reflector = r; radio.problem = nil; Haptics.tap()
    }
}

// MARK: - Display

/// The radio's own screen. It stays dark in both appearances, like a lit panel.
struct RadioDisplay: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    @Environment(NetworkModel.self) private var network
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            layout {
                Group {
                    if settings.callsignIsValid { Text(verbatim: Callsign.normalize(settings.values.callsign)) } else { Text("Listener") }
                }
                .font(.title.weight(.bold).width(.expanded)).lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier("display-callsign")
                if !typeSize.isAccessibilitySize { Spacer() }
                Group {
                    if let id = settings.dmrID { Text("DMR ID \(String(id))") } else { Text("No DMR ID") }
                }
                .font(.subheadline.monospacedDigit()).foregroundStyle(Color.foam)
            }
            Divider().overlay(Color.midAegean)
            VStack(alignment: .leading, spacing: 4) {
                Text(status).font(.headline).foregroundStyle(statusColour).accessibilityIdentifier("display-status")
                detail.font(.subheadline).foregroundStyle(.white.opacity(0.85)).lineLimit(2, reservesSpace: true)
            }
            WaveMeter(levels: radio.ptt.state == .onAir ? radio.txLevels : radio.rxLevels, colour: radio.ptt.state == .onAir ? .onAir : .foam)
                .frame(height: 56)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(Color.abyss, in: .rect(cornerRadius: 26, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.midAegean.opacity(0.6)) }
    }

    private var status: LocalizedStringResource {
        switch radio.ptt.state {
        case .linking: return "LINKING SLOTS..."
        case .onAir: return "ON AIR • SPEAK NOW"
        case .timedOut: return "TIME OUT • RELEASE THE KEY"
        case .idle: break
        }
        if let i = radio.incoming { return i.isBlocked ? "A blocked station is talking" : "Receiving \(i.call)" }
        if radio.linkState == .idle, network.dashboard == .live, let status = network.hotspotStatus {
            return status.isIdle ? "Hotspot: Ready" : "Hotspot: \(status.state)"
        }
        if radio.linkState == .idle, network.dashboard == .live { return "Hotspot connected" }
        switch radio.linkState {
        case .idle: return "Not connected"
        case .linking: return "Connecting..."
        case .linked: return "Listening"
        case .failed: return "Disconnected"
        }
    }
    private var statusColour: Color {
        switch radio.ptt.state { case .onAir, .timedOut: .onAir; default: .foam }
    }
    private var detail: Text {
        if radio.ptt.state == .onAir { return Text("\(Duration.seconds(radio.remaining.rounded()).formatted(.time(pattern: .minuteSecond))) left") }
        if case .failed(let e) = radio.linkState { return Text(e.message) }
        if let i = radio.incoming { return i.isBlocked ? Text("Its sound is off. Wait until it finishes before you talk.") : Text(verbatim: i.target) }
        if let heard = radio.lastHeard, radio.isLinked { return Text("Last heard: \(heard.call)") }
        return radio.isEcho ? Text("Echo test") : Text(verbatim: radio.channelName)
    }
}

/// Who is talking, or who talked last, with a way to report or block them.
struct HeardStationButton: View {
    @Environment(RadioModel.self) private var radio
    @Environment(OperatorSettings.self) private var settings
    @Environment(\.openStationMenu) private var open
    var body: some View {
        if let s = radio.incoming ?? radio.lastHeard, !s.isBlocked, !radio.isEcho {
            Button { open(Station(call: s.call, dmrID: s.sourceID, channel: "\(settings.values.mode.shortName) \(radio.channelName)")) } label: {
                Label("Report or block \(s.call)", systemImage: "flag").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.glass).accessibilityIdentifier("station-menu")
        }
    }
}

/// Sound drawn as a wave: kymata are waves in Greek.
struct WaveMeter: View {
    let levels: [Float], colour: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Canvas { context, size in
            let middle = size.height / 2, step = size.width / CGFloat(max(1, levels.count - 1))
            var base = Path()
            base.move(to: CGPoint(x: 0, y: middle)); base.addLine(to: CGPoint(x: size.width, y: middle))
            context.stroke(base, with: .color(colour.opacity(0.35)), lineWidth: 1)
            guard levels.contains(where: { $0 > 0.01 }) else { return }
            for (scale, opacity) in [(1.0, 1.0), (0.55, 0.5)] {
                var wave = Path()
                wave.move(to: CGPoint(x: 0, y: middle))
                for i in 1..<levels.count {
                    let up: CGFloat = i % 2 == 0 ? -1 : 1
                    let x = CGFloat(i) * step, y = middle + up * CGFloat(levels[i]) * middle * 0.95 * scale
                    let from = CGPoint(x: CGFloat(i - 1) * step, y: middle + -up * CGFloat(levels[i - 1]) * middle * 0.95 * scale)
                    wave.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: from.x + step / 2, y: from.y), control2: CGPoint(x: x - step / 2, y: y))
                }
                context.stroke(wave, with: .color(colour.opacity(opacity)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Audio level")
        .accessibilityValue(Double(levels.last ?? 0).formatted(.percent.precision(.fractionLength(0))))
    }
}

// MARK: - Licence

struct LicenceGate: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    var body: some View {
        @Bindable var settings = settings
        Toggle(isOn: $settings.values.licenceConfirmed) {
            VStack(alignment: .leading, spacing: 3) {
                Text("I hold an amateur radio licence").font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                Text(!settings.values.licenceConfirmed ? "Transmitting is locked. Listening and lessons work without a licence."
                     : settings.callsignIsValid ? "Transmitting is unlocked." : "Transmitting is unlocked once your callsign is set.")
                    .font(.footnote).foregroundStyle(Color.inkSoft)
            }
        }
        .tint(.midAegean)
        .accessibilityIdentifier("licence-toggle")
        .card()
        .onChange(of: settings.values.licenceConfirmed) { radio.disconnect(); radio.problem = nil }
    }
}

// MARK: - Dock

struct PTTDock: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    @GestureState private var touching = false

    var body: some View {
        VStack(spacing: 10) {
            if let problem = radio.problem {
                if problem == .setup(.vocoder) && !settings.values.hotspot.host.isEmpty {
                    Notice(text: "Your hotspot is connected, so talk and listen on your radio. To hear DMR on this phone too, add your own AMBE hardware in Settings.", symbol: "radio")
                        .accessibilityIdentifier("ptt-problem")
                } else {
                    Notice(text: problem.message, symbol: "exclamationmark.triangle.fill").accessibilityIdentifier("ptt-problem")
                }
            }
            if settings.values.mode.carriesVoice {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        side(radio.linkState == .idle || isFailed ? "Connect" : "Disconnect", symbol: "power", isOn: radio.isLinked, id: "link-button") { radio.toggleLink() }
                        key
                        side("Sign off with 73", symbol: nil, isOn: radio.signingOff, id: "seventy-three") { radio.signingOff.toggle(); Haptics.tap() }
                            .disabled(!radio.isLinked)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: 620)
        .animation(.snappy, value: radio.problem)
    }
    private var isFailed: Bool { if case .failed = radio.linkState { true } else { false } }

    private func side(_ title: LocalizedStringKey, symbol: String?, isOn: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group { if let symbol { Image(systemName: symbol) } else { Text(verbatim: "73") } }
                .font(.title3.weight(.bold)).foregroundStyle(isOn ? Color.white : Color.ink)
                .frame(width: 64).frame(minHeight: 76, maxHeight: .infinity).contentShape(.rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? .regular.tint(.deepAegean).interactive() : .regular.interactive(), in: .rect(cornerRadius: 26, style: .continuous))
        .accessibilityLabel(title).accessibilityIdentifier(id).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var key: some View {
        VStack(spacing: 2) {
            Text(title).font(.headline).multilineTextAlignment(.center)
            if radio.signingOff, radio.ptt.state == .idle { Text("Logs the contact when you let go").font(.caption).multilineTextAlignment(.center) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 76)
        .background(alignment: .leading) {
            if radio.ptt.state == .linking {
                GeometryReader { g in Color.foam.opacity(0.45).frame(width: g.size.width * radio.preRoll) }.clipShape(.rect(cornerRadius: 26, style: .continuous))
            }
        }
        .contentShape(.rect(cornerRadius: 26))
        .glassEffect(.regular.tint(tint).interactive(), in: .rect(cornerRadius: 26, style: .continuous))
        // GestureState also resets when the system cancels the touch, so the key cannot stick.
        .gesture(DragGesture(minimumDistance: 0).updating($touching) { _, down, _ in down = true })
        .onChange(of: touching) { _, down in down ? radio.pressKey() : radio.releaseKey() }
        .accessibilityElement()
        .accessibilityLabel(Text(title)).accessibilityAddTraits(.isButton).accessibilityIdentifier("ptt")
        .accessibilityHint("Double tap to start talking, and again to stop.")
        .accessibilityAction { radio.ptt.state == .idle ? radio.pressKey() : radio.releaseKey() }
    }
    private var title: LocalizedStringResource {
        switch radio.ptt.state {
        case .idle: "Hold to talk"
        case .linking: "LINKING SLOTS..."
        case .onAir: "ON AIR • SPEAK NOW"
        case .timedOut: "TIME OUT • RELEASE THE KEY"
        }
    }
    private var tint: Color {
        switch radio.ptt.state { case .idle: .deepAegean; case .linking: .midAegean; case .onAir, .timedOut: .onAirDeep }
    }
}

// MARK: - Talkgroup entry

struct TalkgroupEntry: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    @Environment(\.dismiss) private var dismiss
    @State private var number = ""
    @State private var name = ""
    @FocusState private var focused: Bool
    private var id: Int? { Int(number).flatMap { Talkgroup.isValid($0) ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Talkgroup number", text: $number).keyboardType(.numberPad).focused($focused).accessibilityIdentifier("tg-number")
                TextField("Name (optional)", text: $name)
            }
            .navigationTitle("Other talkgroup").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Select") {
                        guard let id else { return }
                        if id != Talkgroup.disconnect, !settings.talkgroups.contains(where: { $0.id == id }) { settings.values.customTalkgroups.append(Talkgroup(id: id, name: name)) }
                        radio.select(talkgroup: id); dismiss()
                    }
                    .disabled(id == nil).accessibilityIdentifier("tg-select")
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - YSF and NXDN

struct HotspotPanel: View {
    let mode: RadioMode
    @Environment(OperatorSettings.self) private var settings
    @Environment(NetworkModel.self) private var network

    var body: some View {
        VStack(spacing: 14) {
            Notice(text: "\(mode.shortName) voice stays on your radio and hotspot, because its voice coder runs in radio hardware. Switch modes and watch activity from here.")
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Hotspot")
                switch network.remote {
                case .idle:
                    if settings.values.hotspot.host.isEmpty {
                        Text("Add your Pi-Star or WPSD address in Settings.").foregroundStyle(Color.inkSoft)
                        NavigationLink("Open Settings") { SettingsView() }.accessibilityIdentifier("hotspot-settings")
                    } else {
                        Text(verbatim: settings.values.hotspot.host).foregroundStyle(Color.inkSoft)
                        Button("Connect") { network.connectRemote() }.accessibilityIdentifier("hotspot-connect")
                    }
                case .connecting: ProgressView("Connecting...")
                case .failed(let e):
                    Text(e.message).foregroundStyle(Color.ink)
                    Button("Try again") { network.connectRemote() }
                case .connected:
                    Button { network.switchHotspot(to: mode) } label: { Text("Switch hotspot to \(mode.shortName)").frame(maxWidth: .infinity, minHeight: 36) }
                        .buttonStyle(.borderedProminent).tint(.deepAegean).accessibilityIdentifier("hotspot-switch")
                    if let ok = network.remoteAccepted {
                        Label(ok ? "The hotspot accepted the change." : "The hotspot refused the change. Turn the mode on in its settings first.", systemImage: ok ? "checkmark.circle" : "xmark.circle")
                            .font(.footnote)
                    }
                    Button("Disconnect") { network.disconnectRemote() }
                }
            }.card()
            HotspotDashboard(limit: 5)
            let activity = network.activity.filter { !settings.isBlocked($0.source, id: nil) }
            if !activity.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Hotspot activity")
                    ForEach(Array(activity.prefix(8).enumerated()), id: \.offset) { _, a in
                        HStack {
                            Text(verbatim: a.source).fontWeight(.semibold); Spacer(); Text(verbatim: "\(a.mode) \(a.destination)").foregroundStyle(Color.inkSoft)
                            StationMenuButton(station: Station(call: a.source, dmrID: nil, channel: "\(a.mode) \(a.destination)"))
                        }
                    }
                }.card()
            }
        }
    }
}

// MARK: - BrandMeister hotspot

struct BrandMeisterView: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(NetworkModel.self) private var network
    @Environment(\.dismiss) private var dismiss
    @State private var newStatic = ""
    @State private var slot = 0

    var body: some View {
        List {
            if settings.hotspotID == nil {
                Text("Enter your 7-digit DMR ID in Settings.")
            } else {
                if let e = network.apiError { Label { Text(e.message) } icon: { Image(systemName: "exclamationmark.triangle.fill") } }
                SwiftUI.Section("Status") {
                    LabeledContent("Hotspot ID", value: settings.hotspotID.map(String.init) ?? "")
                    if let d = network.device {
                        LabeledContent("Callsign", value: d.callsign)
                        LabeledContent("Last seen", value: d.lastSeen.isEmpty ? "–" : d.lastSeen)
                        if let m = d.master { LabeledContent("Server", value: String(m)) }
                        if !d.hardware.isEmpty { LabeledContent("Hardware", value: d.hardware) }
                    } else if network.isLoading { ProgressView() }
                }
                if let p = network.profile {
                    SwiftUI.Section("Static talkgroups") {
                        ForEach(p.statics) { s in row(s) }.onDelete { i in i.map { p.statics[$0] }.forEach(network.removeStatic) }
                        HStack {
                            TextField("Talkgroup number", text: $newStatic).keyboardType(.numberPad)
                            Picker("Slot", selection: $slot) { Text("Simplex").tag(0); Text(verbatim: "TS1").tag(1); Text(verbatim: "TS2").tag(2) }.labelsHidden()
                            Button("Add") { if let id = Int(newStatic), Talkgroup.isValid(id) { network.addStatic(id, slot: slot); newStatic = "" } }
                                .disabled(Int(newStatic).map(Talkgroup.isValid) != true)
                        }
                    }
                    SwiftUI.Section("Dynamic talkgroups") {
                        if p.dynamics.isEmpty { Text("None").foregroundStyle(.secondary) }
                        ForEach(p.dynamics) { row($0) }
                        Button("Disconnect all (TG 4000)", systemImage: "phone.down") { network.unlinkHotspot() }
                    }
                }
            }
        }
        .navigationTitle("BrandMeister hotspot").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .topBarLeading) { Button("Refresh", systemImage: "arrow.clockwise") { network.refreshHotspot() } }
        }
        .refreshable { network.refreshHotspot() }
        .onAppear { network.refreshHotspot() }
    }
    private func row(_ s: BMSubscription) -> some View {
        LabeledContent { Text(verbatim: s.slot == 0 ? "" : "TS\(s.slot)") } label: { Text(verbatim: "TG \(s.talkgroup)") }
    }
}
