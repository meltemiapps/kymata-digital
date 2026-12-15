// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The transmit gate and key-up sequence, free of clocks and UI so it can be tested exactly.
/// The owner feeds in monotonic time through `tick`.
public struct PTTStateMachine: Sendable {
    public enum State: Equatable, Sendable { case idle, linking, onAir, timedOut }
    public enum Denial: Error, Equatable, Sendable {
        case invalidCallsign, licenceNotConfirmed, modeHasNoVoice, notLinked, channelBusy, missingDMRID
    }
    public enum Event: Equatable, Sendable { case startedLinking, wentOnAir, ended(TimeInterval), cancelled, timedOut }

    public static let preRoll: TimeInterval = 1
    public static let timeOut: TimeInterval = 180

    public private(set) var state: State = .idle
    public private(set) var since: TimeInterval = 0
    public init() {}

    public struct Gate: Sendable {
        public var callsign: String, licenceConfirmed: Bool, mode: RadioMode, linked: Bool, busy: Bool, dmrID: Int?
        public init(callsign: String, licenceConfirmed: Bool, mode: RadioMode, linked: Bool, busy: Bool, dmrID: Int?) {
            self.callsign = callsign; self.licenceConfirmed = licenceConfirmed; self.mode = mode
            self.linked = linked; self.busy = busy; self.dmrID = dmrID
        }
        public var denial: Denial? {
            if !Callsign.isValid(callsign) { return .invalidCallsign }
            if !licenceConfirmed { return .licenceNotConfirmed }
            if !mode.carriesVoice { return .modeHasNoVoice }
            if mode == .dmr, !DMRID.isValid(dmrID ?? 0) { return .missingDMRID }
            if !linked { return .notLinked }
            if busy { return .channelBusy }
            return nil
        }
    }

    public mutating func press(at now: TimeInterval, gate: Gate) throws(Denial) -> Event? {
        guard state == .idle else { return nil }
        if let denial = gate.denial { throw denial }
        state = .linking; since = now
        return .startedLinking
    }

    public mutating func tick(at now: TimeInterval) -> Event? {
        switch state {
        case .linking where now - since >= Self.preRoll:
            state = .onAir; since = now
            return .wentOnAir
        case .onAir where now - since >= Self.timeOut:
            state = .timedOut
            return .timedOut
        default: return nil
        }
    }

    /// Releasing before the pre-roll ends sends nothing. After a time-out the key must be released to reset.
    public mutating func release(at now: TimeInterval) -> Event? {
        defer { state = .idle }
        switch state {
        case .linking: return .cancelled
        case .onAir: return .ended(now - since)
        case .idle, .timedOut: return nil
        }
    }

    /// 0...1 through the pre-roll.
    public func preRollProgress(at now: TimeInterval) -> Double {
        state == .linking ? min(1, max(0, (now - since) / Self.preRoll)) : 0
    }
    public func remaining(at now: TimeInterval) -> TimeInterval {
        state == .onAir ? max(0, Self.timeOut - (now - since)) : Self.timeOut
    }
}
