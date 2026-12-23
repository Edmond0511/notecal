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

    @Test(arguments: [
        ("20261219", "20261130", "20270103", 35),
        ("20260215", "20260126", "20260301", 35),
        ("20261115", "20261026", "20261206", 42),
        ("20270210", "20270201", "20270307", 35),
    ] as [(DayKey, DayKey, DayKey, Int)])
    func gridHasWholeWeeksFromMonday(day: DayKey, first: DayKey, last: DayKey, count: Int) throws {
        let days = CalendarMonth.grid(containing: day, weekStart: .monday)
        #expect(days.first == first)
        #expect(days.last == last)
        #expect(days.count == count)
        #expect(Set(days).count == count)
        let start = try #require(days.first.flatMap { DayKeys.date(from: $0) })
        #expect(Calendar.current.component(.weekday, from: start) == 2)
        let date = try #require(DayKeys.date(from: day))
        let length = try #require(Calendar.current.range(of: .day, in: .month, for: date)?.count)
        #expect(days.filter { $0.prefix(6) == day.prefix(6) }.count == length)
    }

    @Test func malformedDayHasNoGrid() {
        #expect(CalendarMonth.grid(containing: "abc").isEmpty)
    }
}
