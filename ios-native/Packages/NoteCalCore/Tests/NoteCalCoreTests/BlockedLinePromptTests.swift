import Foundation
import Testing
@testable import NoteCalCore

struct BlockedLinePromptTests {
    private let today = "20260115"

    private func withUser(_ body: (BlockedLinePrompt) -> Void) throws {
        let suite = "BlockedLinePromptTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        body(BlockedLinePrompt(defaults: defaults))
    }

    private func blocked(_ change: (inout BlockedLinePrompt.Situation) -> Void = { _ in }) -> BlockedLinePrompt.Situation {
        var situation = BlockedLinePrompt.Situation()
        (situation.hasBlockedLine, situation.entriesLeft) = (true, 0)
        change(&situation)
        return situation
    }

    @Test func opensOncePerDay() throws {
        try withUser { prompt in
            #expect(prompt.isDue(in: blocked(), on: today))
            #expect(prompt.isDue(in: blocked(), on: today), "asking does not use up the day")
            prompt.recordOpening(on: today)
            #expect(!prompt.isDue(in: blocked(), on: today))
            #expect(prompt.isDue(in: blocked(), on: "20260116"))
        }
    }

    @Test func eachUserHasTheirOwnDay() throws {
        try withUser { first in
            first.recordOpening(on: today)
            try? withUser { #expect($0.isDue(in: blocked(), on: today)) }
        }
    }

    @Test func waitsWhileSomethingElseGoesOn() throws {
        try withUser { prompt in
            #expect(!prompt.isDue(in: blocked { $0.isLookingUp = true }, on: today))
            #expect(!prompt.isDue(in: blocked { $0.isDictating = true }, on: today))
            #expect(!prompt.isDue(in: blocked { $0.isCovered = true }, on: today))
            #expect(!prompt.isDue(in: blocked { $0.isOnline = false }, on: today))
            #expect(prompt.isDue(in: blocked(), on: today), "waiting does not use up the day")
        }
    }

    @Test func staysClosedWhenTheLineCanStillBeAnswered() throws {
        try withUser { prompt in
            #expect(!prompt.isDue(in: blocked { $0.entriesLeft = 1 }, on: today), "refunded")
            #expect(!prompt.isDue(in: blocked { $0.entriesLeft = nil }, on: today), "unknown")
            #expect(!prompt.isDue(in: blocked { $0.hasBlockedLine = false }, on: today), "answered")
            #expect(!prompt.isDue(in: blocked { $0.isPro = true }, on: today))
        }
    }
}
