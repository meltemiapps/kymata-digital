// SPDX-License-Identifier: GPL-3.0-or-later
import Testing
@testable import KymataCore

@Suite struct PracticeTests {
    @Test func wholeContact() {
        var p = PracticeSession()
        p.select(talkgroup: 91, at: 0); #expect(p.feedback == .wrongTalkgroup && p.step == .tune)
        p.select(talkgroup: 235, at: 1); #expect(p.step == .callCQ)
        p.press(at: 3); #expect(p.feedback == .doubled && p.pressedAt == nil)
        p.press(at: 5.5); #expect(p.feedback == .tooSoon)
        p.press(at: 6.1); #expect(p.pressedAt == 6.1 && !p.isOnAir(at: 7) && p.isOnAir(at: 7.2))
        p.release(at: 8); #expect(p.feedback == .tooBrief && p.step == .callCQ)
        p.press(at: 9); p.release(at: 12.1); #expect(p.step == .report && p.feedback == .good)
        #expect(!p.remoteIsTalking(at: 12.5) && p.remoteIsTalking(at: 14))
        p.press(at: 12.5); #expect(p.feedback == .doubled)
        p.press(at: 18.2); p.release(at: 22); #expect(p.step == .signOff)
        p.press(at: 28.1); p.release(at: 32); #expect(p.step == .unlink)
        p.press(at: 40); #expect(p.pressedAt == nil)
        p.select(talkgroup: 4000, at: 41); #expect(p.step == .done && p.mistakes == 5)
    }
}
