// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import KymataCore
import Observation
import UIKit

/// The transceiver: one link, one key, one voice at a time.
@MainActor @Observable
final class RadioModel {
    enum LinkState: Equatable { case idle, linking, linked(String), failed(LinkError) }
    enum Problem: Equatable { case gate(PTTStateMachine.Denial), microphone, setup(Setup) }
    enum Setup: Equatable { case vocoder, network, reflector, hotspot }
    struct Incoming: Equatable { var call: String, sourceID: Int?, target: String, isBlocked = false }
    struct Contact: Equatable { var call: String, dmrID: Int?, start: Date }

    private(set) var linkState = LinkState.idle
    private(set) var ptt = PTTStateMachine()
    private(set) var incoming: Incoming?
    private(set) var lastHeard: Incoming?
    private(set) var contact: Contact?
    private(set) var txLevels = [Float](repeating: 0, count: RadioModel.bars)
    private(set) var rxLevels = [Float](repeating: 0, count: RadioModel.bars)
    private(set) var lastOver: TimeInterval?
    private(set) var now: TimeInterval = RadioModel.clock
    var signingOff = false
    var problem: Problem?
    /// Set when an over signed with 73 ends. The view saves it and clears it.
    var finishedContact: QSO?
    /// Set when a live network is asked for before the terms are accepted. The view shows them and clears it.
    var termsNeeded = false

    static let bars = 48
    private let settings: OperatorSettings, network: NetworkModel, audio: any AudioIO, loopbackOnly: Bool
    private var link: (any VoiceLink)?
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var pump: Task<Void, Never>?
    @ObservationIgnored private var keyIsDown = false
    /// Stays set after a blocked over ends, because a voice chip can deliver its last sound late.
    @ObservationIgnored private var muted = false
    @ObservationIgnored private var received = Peak()
    @ObservationIgnored private var sent = Peak()

    /// One meter bar for every three 20 ms frames.
    private struct Peak {
        var level: Float = 0, count = 0
        mutating func add(_ l: Float) -> Float? {
            level = max(level, l); count += 1
            guard count == 3 else { return nil }
            defer { level = 0; count = 0 }
            return level
        }
    }

    private static var clock: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(settings: OperatorSettings, network: NetworkModel, audio: any AudioIO, loopbackOnly: Bool) {
        self.settings = settings; self.network = network; self.audio = audio; self.loopbackOnly = loopbackOnly
    }

    var isLinked: Bool { if case .linked = linkState { true } else { false } }
    var isEcho: Bool { settings.values.mode == .m17 && settings.values.reflector.isEcho }
    var preRoll: Double { ptt.preRollProgress(at: now) }
    var remaining: TimeInterval { ptt.remaining(at: now) }

    var gate: PTTStateMachine.Gate {
        // The echo channel never reaches a network, so nobody needs a licence to try it.
        let v = settings.values
        return .init(callsign: isEcho ? "N0CALL" : v.callsign, licenceConfirmed: isEcho || v.licenceConfirmed, mode: v.mode,
                     linked: isLinked, busy: incoming != nil, dmrID: settings.dmrID)
    }

    // MARK: Link

    func select(mode: RadioMode) {
        guard mode != settings.values.mode else { return }
        disconnect()
        settings.values.mode = mode
        problem = nil; lastHeard = nil; contact = nil
        Haptics.tap()
    }

    func select(talkgroup id: Int) {
        Haptics.tap()
        if id == Talkgroup.disconnect { return unlink() }
        settings.values.talkgroup = id
        contact = nil
        if let dmr = link as? DMRLink { Task { await dmr.select(talkgroup: id) } }
        network.follow(talkgroup: id)
    }

    /// TG 4000: over the voice link when there is one, and through the hotspot's own account when a token is saved.
    func unlink() {
        if let dmr = link as? DMRLink { Task { await dmr.unlink() } }
        network.unlinkHotspot()
        contact = nil
    }

    func toggleLink() { if link == nil { connect() } else { disconnect() } }

    private func makeLink() -> (any VoiceLink)? {
        let v = settings.values, call = Callsign.base(v.callsign)
        if loopbackOnly { return LoopbackLink() }
        switch v.mode {
        case .m17:
            if v.reflector.isEcho { return LoopbackLink() }
            guard !v.reflector.host.isEmpty else { problem = .setup(.reflector); return nil }
            let canSend = settings.callsignIsValid && v.licenceConfirmed
            return M17Link(reflector: v.reflector, callsign: canSend ? call : nil)
        case .dmr:
            guard settings.callsignIsValid else { problem = .gate(.invalidCallsign); return nil }
            guard let id = settings.dmrID, let hotspot = settings.hotspotID else { problem = .gate(.missingDMRID); return nil }
            guard !v.vocoder.host.isEmpty else { problem = .setup(.vocoder); return nil }
            let password = settings.secret(.hotspotPassword)
            guard !v.master.host.isEmpty, !password.isEmpty else { problem = .setup(.network); return nil }
            return DMRLink(.init(master: v.master, vocoder: v.vocoder, callsign: call, dmrID: id, hotspotID: hotspot, password: password),
                           talkgroup: v.talkgroup)
        case .dstar:
            guard settings.callsignIsValid else { problem = .gate(.invalidCallsign); return nil }
            guard !v.vocoder.host.isEmpty else { problem = .setup(.vocoder); return nil }
            guard !v.dstarHost.host.isEmpty, !v.dstarReflector.isEmpty else { problem = .setup(.reflector); return nil }
            return DStarLink(.init(reflector: v.dstarReflector, host: v.dstarHost, module: v.dstarModule, vocoder: v.vocoder, callsign: call))
        case .ysf, .nxdn:
            problem = .gate(.modeHasNoVoice); return nil
        }
    }

    /// The echo channel stays on the device, so it needs no terms.
    private func mayUseNetwork() -> Bool {
        let ok = isEcho || settings.termsAccepted
        if !ok { termsNeeded = true }
        return ok
    }

    func block(_ s: BlockedStation) {
        var s = s
        if s.dmrID == nil { s.dmrID = network.dmrID(for: s.call) }
        settings.block(s)
        if var i = incoming, settings.isBlocked(i.call, id: i.sourceID) { muted = true; i.isBlocked = true; incoming = i; rxLevels = .init(repeating: 0, count: Self.bars) }
        if let h = lastHeard, settings.isBlocked(h.call, id: h.sourceID) { lastHeard = nil }
    }

    func connect() {
        guard link == nil, mayUseNetwork(), let link = makeLink() else { return }
        self.link = link
        problem = nil; linkState = .linking
        audio.start()
        listener = Task { [weak self] in
            await link.connect()
            for await event in link.events { self?.handle(event) }
        }
    }

    func disconnect() {
        releaseKey(); pump?.cancel(); pump = nil
        listener?.cancel(); listener = nil
        if let link { Task { await link.disconnect() } }
        link = nil; linkState = .idle; incoming = nil; signingOff = false
        clearLevels(); audio.stop()
    }

    private func handle(_ event: LinkEvent) {
        switch event {
        case .linked(let name): linkState = .linked(name); Haptics.success()
        case .failed(let error):
            disconnect(); linkState = .failed(error); Haptics.failure()
        case .receiving(let call, let id, let target):
            let name = call.isEmpty ? id.flatMap { network.callsign(for: $0) } ?? id.map { "ID \($0)" } ?? "?" : call
            // A blocked station still holds the channel, so the key stays locked until it finishes.
            muted = settings.isBlocked(name, id: id)
            incoming = Incoming(call: name, sourceID: id, target: target, isBlocked: muted)
            if !muted { lastHeard = incoming; audio.beginReceive() }
        case .audio(let pcm):
            guard !muted else { return }
            audio.play(pcm)
            if let bar = received.add(Self.level(pcm)) { push(bar, to: \.rxLevels) }
        case .receiveEnded:
            incoming = nil
            if settings.values.courtesyTones && !muted { audio.tone(.over) }
            rxLevels = .init(repeating: 0, count: Self.bars)
        }
    }

    // MARK: Key

    func pressKey() {
        guard !keyIsDown else { return }
        keyIsDown = true; problem = nil
        guard mayUseNetwork() else { return }
        if let denial = gate.denial { problem = .gate(denial); Haptics.failure(); return }
        Task {
            guard await audio.requestMicrophone() else { problem = .microphone; Haptics.failure(); return }
            guard keyIsDown else { return }   // released while the permission prompt was up
            beginPreRoll()
        }
    }

    private func beginPreRoll() {
        now = Self.clock
        do { guard try ptt.press(at: now, gate: gate) != nil else { return } } catch { problem = .gate(error); Haptics.failure(); return }
        Haptics.key()
        audio.prepareCapture()
        if settings.values.courtesyTones { audio.tone(.link) }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled else { return }
                tick()
            }
        }
    }

    private func tick() {
        now = Self.clock
        switch ptt.tick(at: now) {
        case .wentOnAir: goOnAir()
        case .timedOut:
            finishOver(seconds: PTTStateMachine.timeOut)
            audio.tone(.warning); Haptics.failure()
        default: break
        }
    }

    private func goOnAir() {
        guard let link else { return }
        Haptics.success()
        if settings.values.courtesyTones { audio.tone(.go) }
        let frames = audio.capture()
        // The microphone delivers in bursts. The network wants one 20 ms frame every 20 ms.
        pump = Task { [weak self] in
            await link.beginTransmit()
            let clock = ContinuousClock()
            var due = clock.now
            for await frame in frames {
                self?.meter(frame)
                await link.send(frame)
                due = max(due + .milliseconds(20), clock.now - .milliseconds(100))
                try? await clock.sleep(until: due)
            }
            await link.endTransmit()
        }
    }

    func releaseKey() {
        guard keyIsDown else { return }
        keyIsDown = false
        now = Self.clock
        let event = ptt.release(at: now)
        ticker?.cancel(); ticker = nil
        switch event {
        case .ended(let seconds):
            finishOver(seconds: seconds)
            if settings.values.courtesyTones { audio.tone(.over) }
            Haptics.key()
        case .cancelled: audio.endCapture()
        default: break
        }
    }

    private func finishOver(seconds: TimeInterval) {
        audio.endCapture()
        lastOver = seconds
        txLevels = .init(repeating: 0, count: Self.bars)
        let end = Date.now
        if contact == nil || contact?.call.isEmpty == true {
            contact = Contact(call: lastHeard.map { $0.call } ?? "", dmrID: lastHeard?.sourceID, start: contact?.start ?? end - seconds)
        }
        guard signingOff, !isEcho, let contact else { signingOff = false; return }
        signingOff = false
        finishedContact = QSO(call: contact.call, stationCallsign: Callsign.normalize(settings.values.callsign), mode: settings.values.mode,
                              talkgroup: channelName, comment: "73", dmrID: contact.dmrID, start: contact.start, end: end)
        self.contact = nil; lastHeard = nil
    }

    var channelName: String {
        let v = settings.values
        switch v.mode {
        case .m17: return "\(v.reflector.name) \(v.reflector.module)"
        case .dmr: return "TG \(v.talkgroup)"
        case .dstar: return "\(v.dstarReflector) \(v.dstarModule)"
        case .ysf, .nxdn: return v.mode.shortName
        }
    }

    // MARK: Meters

    private func meter(_ pcm: [Int16]) {
        guard ptt.state == .onAir else { return }
        if let bar = sent.add(Self.level(pcm)) { push(bar, to: \.txLevels) }
    }
    private func push(_ level: Float, to path: ReferenceWritableKeyPath<RadioModel, [Float]>) {
        var l = self[keyPath: path]; l.removeFirst(); l.append(level); self[keyPath: path] = l
    }
    private func clearLevels() { rxLevels = .init(repeating: 0, count: Self.bars); txLevels = rxLevels }

    /// RMS on a decibel scale: silence is 0, full scale is 1.
    nonisolated static func level(_ pcm: [Int16]) -> Float {
        guard !pcm.isEmpty else { return 0 }
        let sum = pcm.reduce(Float(0)) { $0 + Float($1) * Float($1) }
        let rms = (sum / Float(pcm.count)).squareRoot() / 32768
        return rms > 0 ? min(1, max(0, (20 * log10(rms) + 54) / 48)) : 0
    }
}

@MainActor
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func key() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func failure() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}
