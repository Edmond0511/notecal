import Foundation
import Testing
@testable import NoteCalCore

struct CalendarMonthTests {
    @Test(arguments: [
        (1, .under), (899, .under), (900, .onGoal), (1000, .onGoal), (1001, .over), (0, nil), (-5, nil),
    ] as [(Double, CalendarMonth.Status?)])
    func statusFollowsTheShareOfTheTarget(consumed: Double, status: CalendarMonth.Status?) {
        #expect(CalendarMonth.Status(consumed: consumed, target: 1000) == status)
    }

    @Test func noStatusWithoutATarget() {
        #expect(CalendarMonth.Status(consumed: 500, target: 0) == nil)
        #expect(CalendarMonth.Status(consumed: 500, target: -1) == nil)
    }

    @Test(arguments: [
        ("20261219", "20261129", "20270102", 35),
        ("20260215", "20260201", "20260307", 35),
        ("20260831", "20260726", "20260905", 42),
        ("20240229", "20240128", "20240302", 35),
    ] as [(DayKey, DayKey, DayKey, Int)])
    func gridHasWholeWeeksFromSunday(day: DayKey, first: DayKey, last: DayKey, count: Int) {
        let days = CalendarMonth.grid(containing: day)
        #expect(days.first == first)
        #expect(days.last == last)
        #expect(days.count == count)
        #expect(Set(days).count == count)
    }

    @Test func malformedDayHasNoGrid() {
        #expect(CalendarMonth.grid(containing: "abc").isEmpty)
    }
}
