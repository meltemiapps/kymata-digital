// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// A rehearsed contact with the real timing rules. Nothing leaves the device.
public struct PracticeSession: Sendable {
    public enum Step: Int, CaseIterable, Sendable { case tune, callCQ, report, signOff, unlink, done }
    public enum Feedback: Equatable, Sendable { case wrongTalkgroup, doubled, tooSoon, tooBrief, good }

    /// Time to leave after the other carrier drops, so others can break in and the repeater can reset.
    public static let gap: TimeInterval = 1
    public static let shortestOver: TimeInterval = 2
    public static let talkgroup = 235

    public private(set) var step = Step.tune
    public private(set) var feedback: Feedback?
    public private(set) var remoteStarts: TimeInterval = 0, remoteEnds: TimeInterval = 0
    public private(set) var pressedAt: TimeInterval?
    public private(set) var mistakes = 0
    public init() {}

    public func remoteIsTalking(at now: TimeInterval) -> Bool { now >= remoteStarts && now < remoteEnds }
    public func isOnAir(at now: TimeInterval) -> Bool { pressedAt.map { now - $0 >= PTTStateMachine.preRoll } ?? false }
    /// 0...1 through the gap after the other station stops.
    public func gapProgress(at now: TimeInterval) -> Double { now < remoteEnds ? 0 : min(1, (now - remoteEnds) / Self.gap) }

    private mutating func wrong(_ f: Feedback) { feedback = f; mistakes += 1 }
    private mutating func advance(at now: TimeInterval, remoteAfter delay: TimeInterval, lasting length: TimeInterval) {
        step = Step(rawValue: step.rawValue + 1) ?? .done
        feedback = .good; remoteStarts = now + delay; remoteEnds = remoteStarts + length
    }

    public mutating func select(talkgroup: Int, at now: TimeInterval) {
        switch step {
        case .tune: talkgroup == Self.talkgroup ? advance(at: now, remoteAfter: 0, lasting: 4) : wrong(.wrongTalkgroup)
        case .unlink: talkgroup == Talkgroup.disconnect ? advance(at: now, remoteAfter: 0, lasting: 0) : wrong(.wrongTalkgroup)
        default: wrong(.wrongTalkgroup)
        }
    }
    public mutating func press(at now: TimeInterval) {
        guard [.callCQ, .report, .signOff].contains(step), pressedAt == nil else { return }
        // Between our over and the reply the channel is about to be used, so that counts as doubling too.
        if now < remoteEnds { return wrong(.doubled) }
        if now < remoteEnds + Self.gap { return wrong(.tooSoon) }
        feedback = nil; pressedAt = now
    }
    public mutating func release(at now: TimeInterval) {
        guard let start = pressedAt else { return }
        pressedAt = nil
        guard now - start - PTTStateMachine.preRoll >= Self.shortestOver else { return wrong(.tooBrief) }
        switch step {
        case .callCQ: advance(at: now, remoteAfter: 1, lasting: 4)
        case .report: advance(at: now, remoteAfter: 1, lasting: 4)
        case .signOff: advance(at: now, remoteAfter: 0, lasting: 0)
        default: break
        }
    }
}
