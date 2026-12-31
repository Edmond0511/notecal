import Foundation
import Testing
@testable import NoteCalKit

@Suite struct VoiceTipTests {
    private let start = Date(timeIntervalSince1970: 1_768_465_800)

    @Test func waitsForTheThirdFood() {
        #expect(!VoiceTip().isDue(foods: 2))
        #expect(VoiceTip().isDue(foods: 3))
    }

    @Test func voiceFromTheMenuNeedsNoFoods() {
        var tip = VoiceTip()
        tip.usedVoiceFromMenu = true
        #expect(tip.isDue(foods: 0))
    }

    @Test func returnsOnceAfterAWeek() {
        var tip = VoiceTip()
        tip.recordShowing(now: start)
        #expect(!tip.isDue(foods: 9, now: start + VoiceTip.pause - 1))
        #expect(tip.isDue(foods: 9, now: start + VoiceTip.pause))
        tip.recordShowing(now: start + VoiceTip.pause)
        #expect(!tip.isDue(foods: 9, now: start + 100 * VoiceTip.pause))
    }

    @Test func neverReturnsOnceDone() {
        var tip = VoiceTip()
        (tip.usedVoiceFromMenu, tip.isDone) = (true, true)
        #expect(!tip.isDue(foods: 9))
    }
}
