// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import KymataCore
import Observation

/// Everything around the voice path: the last-heard feed, BrandMeister hotspot management and hotspot remote control.
@MainActor @Observable
final class NetworkModel {
    enum Feed: Equatable { case off, connecting, live, offline }
    enum Remote: Equatable { case idle, connecting, connected, failed(LinkError) }

    private(set) var calls: [HeardCall] = []
    private(set) var feed = Feed.off
    /// nil follows every talkgroup.
    private(set) var feedTalkgroup: Int?

    private(set) var device: BMDevice?
    private(set) var profile: BMProfile?
    private(set) var isLoading = false
    var apiError: BMError?
    /// Counts finished TG 4000 requests, so the view can confirm each one.
    private(set) var unlinks = 0

    enum Dashboard: Equatable { case off, connecting, live, failed(DashboardError) }
    /// What the operator's own Pi-Star or WPSD hotspot reports on its web dashboard.
    private(set) var dashboard = Dashboard.off
    private(set) var hotspotStatus: HotspotStatus?
    private(set) var hotspotHeard: [HotspotHeard] = []
    @ObservationIgnored private var dashboardTask: Task<Void, Never>?
    private(set) var isScanning = false
    private(set) var scanProgress = 0.0
    private(set) var found: [FoundHotspot] = []
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var dashboardWatchers = 0

    private(set) var remote = Remote.idle
    private(set) var remoteAccepted: Bool?
    private(set) var activity: [HotspotActivity] = []

    private let settings: OperatorSettings, offline: Bool
    @ObservationIgnored private var feedTask: Task<Void, Never>?
    @ObservationIgnored private var control: HotspotControl?
    @ObservationIgnored private var controlTask: Task<Void, Never>?
    private var callsigns: [Int: String] = [:]

    init(settings: OperatorSettings, offline: Bool) { self.settings = settings; self.offline = offline }

    func callsign(for id: Int) -> String? { callsigns[id] }
    func dmrID(for call: String) -> Int? { callsigns.first { $0.value == call }?.key }

    // MARK: Last heard

    func startFeed(talkgroup: Int?) {
        feedTask?.cancel()
        feedTalkgroup = talkgroup; calls = []; feed = .connecting
        if offline { calls = Self.samples(talkgroup); feed = .live; return }
        feedTask = Task { [weak self] in
            var wait = 1
            while !Task.isCancelled {
                do {
                    var batch: [HeardCall] = [], flushed = ContinuousClock.now
                    let joined: @Sendable () -> Void = { Task { @MainActor in if self?.feed == .connecting { self?.feed = .live } } }
                    for try await call in LastHeardStream().calls(talkgroup: talkgroup, joined: joined) {
                        wait = 1; batch.append(call)
                        // The worldwide feed runs to dozens of calls a second.
                        if ContinuousClock.now - flushed > .milliseconds(400) || batch.count == 1 {
                            self?.add(batch); batch = []; flushed = .now
                        }
                    }
                } catch {}
                if Task.isCancelled { return }
                self?.feed = .offline
                try? await Task.sleep(for: .seconds(wait)); wait = min(60, wait * 2)
                if Task.isCancelled { return }
                self?.feed = .connecting
            }
        }
    }
    func follow(talkgroup: Int) { if feed != .off { startFeed(talkgroup: talkgroup) } }
    func stopFeed() { feedTask?.cancel(); feedTask = nil; feed = .off }

    private func add(_ batch: [HeardCall]) {
        feed = .live
        for call in batch {
            callsigns[call.sourceID] = call.callsign
            if let i = calls.firstIndex(where: { $0.id == call.id || ($0.callsign == call.callsign && $0.talkgroup == call.talkgroup) }) { calls.remove(at: i) }
            calls.insert(call, at: 0)
        }
        if calls.count > 100 { calls.removeLast(calls.count - 100) }
        if callsigns.count > 5000 { callsigns = [:] }
    }

    private static func samples(_ talkgroup: Int?) -> [HeardCall] {
        let all = [("SV9DEMO", "Crete", 202, "Greece"), ("2E0DEMO", "Leeds", 235, "UK Wide"), ("W1DEMO", "Boston", 91, "World-wide")]
        return all.enumerated().filter { talkgroup == nil || $0.element.2 == talkgroup }.map { i, c in
            HeardCall(id: "\(i)", callsign: c.0, name: c.1, talkerAlias: "", talkgroupName: c.3, link: "", sourceID: 1_000_000 + i,
                      talkgroup: c.2, start: .now - Double(20 + i * 60), end: .now - Double(12 + i * 60), isGroupVoice: true)
        }
    }

    // MARK: BrandMeister hotspot

    private var client: BrandMeisterClient { BrandMeisterClient(token: settings.secret(.apiToken)) }

    private func perform(_ work: @escaping @MainActor (BrandMeisterClient, Int) async throws -> Void) {
        guard !offline, let id = settings.hotspotID else { return }
        isLoading = true; apiError = nil
        Task {
            do { try await work(client, id) } catch let e as BMError { apiError = e } catch {}
            isLoading = false
        }
    }
    func refreshHotspot() {
        perform { [self] c, id in
            device = nil; profile = nil
            device = try await c.device(id); profile = try await c.profile(id)
        }
    }
    func addStatic(_ talkgroup: Int, slot: Int) {
        perform { [self] c, id in try await c.addStatic(talkgroup, slot: slot, device: id); profile = try await c.profile(id); Haptics.success() }
    }
    func removeStatic(_ s: BMSubscription) {
        perform { [self] c, id in try await c.removeStatic(s.talkgroup, slot: s.slot, device: id); profile = try await c.profile(id) }
    }
    /// Simplex hotspots use slot 0. Repeaters have their dynamic talkgroups on slot 2.
    func unlinkHotspot() {
        guard settings.savedSecrets.contains(.apiToken) else { unlinks += 1; return }
        let slot = profile?.dynamics.first?.slot ?? 0
        perform { [self] c, id in
            try await c.unlink(slot: slot, device: id); unlinks += 1; Haptics.success()
            profile = try? await c.profile(id)
        }
    }

    // MARK: Hotspot remote control

    func connectRemote() {
        disconnectRemote()
        guard !offline else { remote = .connected; return }
        let c = HotspotControl(settings.values.hotspot, password: settings.secret(.remotePassword))
        control = c; remote = .connecting; activity = []
        // The old UDP interface has no login, so the first reply is the only sign of life.
        let isUDP = settings.values.hotspot.interface == .udp
        controlTask = Task { [weak self] in
            await c.connect()
            if isUDP { await c.send("status") }
            for await event in c.events {
                guard let self else { return }
                switch event {
                case .connected: remote = .connected
                case .reply(let ok): remoteAccepted = ok; ok ? Haptics.success() : Haptics.failure()
                case .activity(let a): activity.insert(a, at: 0); if activity.count > 30 { activity.removeLast() }
                case .failed(let e): remote = .failed(e); control = nil
                }
            }
        }
    }
    func switchHotspot(to mode: RadioMode) {
        guard let command = HotspotControl.command(for: mode) else { return }
        remoteAccepted = nil
        if let control { Task { await control.send(command) } }
    }
    func disconnectRemote() {
        controlTask?.cancel(); controlTask = nil
        if let control { Task { await control.disconnect() } }
        control = nil; remote = .idle; remoteAccepted = nil
    }

    // MARK: Own hotspot dashboard

    /// Each screen that shows the hotspot calls this on appear and `unwatchDashboard` on disappear.
    func watchDashboard() {
        dashboardWatchers += 1
        if dashboardTask == nil { startDashboard() }
    }
    func unwatchDashboard() {
        dashboardWatchers = max(0, dashboardWatchers - 1)
        if dashboardWatchers == 0 { dashboardTask?.cancel(); dashboardTask = nil; dashboard = .off }
    }
    /// Starts again from scratch, for a new address.
    func restartDashboard() {
        guard dashboardWatchers > 0 else { return }
        dashboardTask?.cancel(); dashboardTask = nil; startDashboard()
    }

    private func startDashboard() {
        let host = settings.values.hotspot.host
        hotspotStatus = nil; hotspotHeard = []
        guard !host.trimmingCharacters(in: .whitespaces).isEmpty else { dashboard = .off; return }
        dashboard = .connecting
        if offline {
            hotspotStatus = HotspotStatus(state: "Listening DMR", tx: "438.800000 MHz", rx: "438.800000 MHz", dmrID: "123456", colorCode: "1")
            hotspotHeard = Self.dashboardSamples; dashboard = .live; return
        }
        let kind = settings.values.hotspot.kind ?? .piStar
        let reader = Hotspots.reader(kind, host: host, password: kind.needsPassword ? settings.secret(.openSpotPassword) : "")
        dashboardTask = Task { [weak self] in
            while !Task.isCancelled {
                var pause = 2.0
                do {
                    let page = try await reader.read()
                    guard let self, !Task.isCancelled else { return }
                    hotspotStatus = page.status; hotspotHeard = page.heard; dashboard = .live
                } catch {
                    guard let self, !Task.isCancelled else { return }
                    // The last good picture stays on screen under the warning.
                    dashboard = .failed(error as? DashboardError ?? .unreachable)
                    pause = 5
                }
                try? await Task.sleep(for: .seconds(pause))
            }
        }
    }

    /// Looks for hotspots on this network. Each one appears as soon as it answers.
    func findHotspots() {
        scanTask?.cancel(); found = []; scanProgress = 0; isScanning = true
        if offline {
            found = [FoundHotspot(host: "192.168.1.50", kind: .piStar, callsign: "M0DEMO"), FoundHotspot(host: "192.168.1.60", kind: .openSpot)]
            scanProgress = 1; isScanning = false; return
        }
        let extra = settings.values.hotspot.host.isEmpty ? [] : [settings.values.hotspot.host]
        scanTask = Task { [weak self] in
            await HotspotFinder.scan(extra: extra, progress: { p in Task { @MainActor in self?.scanProgress = p } },
                                     found: { h in Task { @MainActor in self?.found.append(h) } })
            self?.isScanning = false
        }
    }
    func stopFinding() { scanTask?.cancel(); scanTask = nil; isScanning = false }

    func choose(_ hotspot: FoundHotspot) {
        stopFinding()
        settings.values.hotspot.kind = hotspot.kind
        settings.values.hotspot.host = hotspot.host
        restartDashboard()
    }
    /// A typed address: asks it what it is first, so an openSPOT gets its login.
    func use(address: String) async {
        let host = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        let kind = offline ? .piStar : await HotspotFinder.probe(host, timeout: 4)?.kind
        settings.values.hotspot.kind = kind ?? .piStar
        settings.values.hotspot.host = host
        restartDashboard()
    }
    func forgetHotspot() {
        settings.values.hotspot.host = ""; settings.values.hotspot.kind = nil
        hotspotStatus = nil; hotspotHeard = []
        restartDashboard()
    }

    private static let dashboardSamples: [HotspotHeard] = [
        HotspotHeard(time: "00:36:41 Dec 16th", mode: "DMR TS2", callsign: "W1DEMO", target: "TG 91", source: "Net", duration: nil),
        HotspotHeard(time: "00:35:59 Dec 16th", mode: "DMR TS2", callsign: "SV9DEMO", target: "TG 91", source: "Net", duration: 12.4, loss: "0%", ber: "0.0%"),
        HotspotHeard(time: "00:35:10 Dec 16th", mode: "DMR TS2", callsign: "2E0DEMO", target: "TG 91", source: "RF", duration: 4.1, loss: "1%", ber: "0.3%"),
    ]
}
