import Testing
@testable import NoteCalCore

@Test(arguments: [
    ("20260119", "Remember what you ate?"), ("20260120", "What did you eat today?"), ("20260121", "What's on the menu?"),
    ("20251231", "What did you eat this day?"), ("20270101", "What are you planning to eat?"),
])
func notePlaceholder(key: DayKey, text: String) {
    #expect(DayKeys.placeholder(for: key, today: "20260120") == text)
}

@Test func neighboringDaysHaveDifferentPlaceholders() throws {
    var day = "20270101"
    for _ in 0..<800 {
        let next = try #require(DayKeys.adding(days: 1, to: day))
        #expect(DayKeys.placeholder(for: day, today: "20260120") != DayKeys.placeholder(for: next, today: "20260120"))
        day = next
    }
}
