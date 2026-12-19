import Foundation
import Testing
@testable import NoteCalCore

struct CalendarDotsTests {
    @Test(arguments: [
        (900, .green), (5000, .green), (899, .yellow), (500, .yellow), (499, .red), (1, .red), (0, nil), (-5, nil),
    ] as [(Double, CalendarDots.Dot?)])
    func colorFollowsTheShareOfTheTarget(consumed: Double, dot: CalendarDots.Dot?) {
        #expect(CalendarDots.dot(consumed: consumed, target: 1000) == dot)
    }

    @Test func noDotWithoutATarget() {
        #expect(CalendarDots.dot(consumed: 500, target: 0) == nil)
        #expect(CalendarDots.dot(consumed: 500, target: -1) == nil)
    }

    @Test(arguments: [
        ("20261219", "20261129", "20270102", 35),
        ("20260215", "20260201", "20260307", 35),
        ("20260831", "20260726", "20260905", 42),
        ("20240229", "20240128", "20240302", 35),
    ] as [(DayKey, DayKey, DayKey, Int)])
    func gridHasWholeWeeksFromSunday(day: DayKey, first: DayKey, last: DayKey, count: Int) {
        let days = CalendarDots.monthGrid(containing: day)
        #expect(days.first == first)
        #expect(days.last == last)
        #expect(days.count == count)
        #expect(Set(days).count == count)
    }

    @Test func malformedDayHasNoGrid() {
        #expect(CalendarDots.monthGrid(containing: "abc").isEmpty)
    }
}
