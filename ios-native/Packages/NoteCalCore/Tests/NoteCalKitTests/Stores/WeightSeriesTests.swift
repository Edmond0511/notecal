import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

struct WeightSeriesTests {
    private let today = "20260131"

    private func entry(_ day: DayKey, _ kg: Double, createdAt: Double = 0) -> WeightEntry {
        WeightEntry(id: "\(day)-\(createdAt)", date: day, weightKg: kg, createdAt: Date(timeIntervalSince1970: createdAt))
    }

    private func goals(_ type: GoalType, targetKg: Double) -> UserGoals {
        GoalsCalculator.calculateGoals(UserGoalsInput(sex: .male, age: 30, heightCm: 180, weightKg: 80, activityLevel: .moderate, goalType: type,
                                                      targetWeightKg: targetKg, timelineWeeks: 12), now: .now)
    }

    private func series(_ entries: [WeightEntry], _ range: WeightSeries.Range = .month, _ units: UnitSystem = .metric,
                        goals: UserGoals? = nil) -> WeightSeries {
        WeightSeries(entries: entries, range: range, units: units, goals: goals, today: today)
    }

    @Test func keepsTheRangeAndThePointBeforeIt() {
        let series = series([entry("20260131", 79), entry("20251231", 82), entry("20260101", 81), entry("20251201", 83)])
        #expect(series.points.map(\.day) == ["20260101", "20260131"])
        #expect(series.lead?.day == "20251231" && series.latest?.day == "20260131")
    }

    @Test func usesTheLastWeightOfADay() {
        let series = series([entry("20260130", 80, createdAt: 2), entry("20260130", 85, createdAt: 1)])
        #expect(series.points.map(\.weight) == [80])
    }

    @Test func trendFollowsSlowlyAndCatchesUpAfterAGap() {
        let points = series([entry("20260101", 80), entry("20260102", 82), entry("20260131", 82)]).points
        #expect(points[0].trend == 80)
        #expect(abs(points[1].trend - 80.27) < 0.01)
        #expect(points[2].trend > 81.9 && points[2].trend < 82)
    }

    @Test func ticksAreRoundAndContainEveryWeight() {
        let series = series([entry("20260101", 81.3), entry("20260131", 78.8)], .month, .imperial)
        #expect(series.ticks == [172, 174, 176, 178, 180])
        #expect(self.series([entry("20260131", 80)]).ticks == [79, 79.5, 80, 80.5, 81])
    }

    @Test func scaleReachesTheTarget() {
        let entries = [entry("20260101", 82), entry("20260131", 79)]
        let below = series(entries, goals: goals(.lose, targetKg: 60)), above = series(entries, goals: goals(.gain, targetKg: 95))
        #expect(below.target == 60 && below.ticks == [60, 65, 70, 75, 80, 85] && below.summary.hasSuffix("19.0 kg to target"))
        #expect(above.target == 95 && above.ticks == [75, 80, 85, 90, 95])
    }

    @Test func summarizesTheChange() {
        #expect(series([entry("20260101", 80), entry("20260131", 80)]).summary == "No change in 30 days")
        #expect(series([entry("20260101", 82), entry("20260131", 79)]).summary == "Down 3.0 kg in 30 days")
        #expect(series([entry("20260101", 79), entry("20260131", 82)], .all).summary == "Up 3.0 kg since Jan 1")
    }

    @Test func saysWhenTheTargetIsReached() {
        #expect(series([entry("20260131", 74)], goals: goals(.lose, targetKg: 75)).summary == "Logged Today · Target reached")
        #expect(series([entry("20260131", 74)], goals: goals(.gain, targetKg: 75)).summary == "Logged Today · 1.0 kg to target")
    }

    @Test func handlesARangeWithoutWeights() {
        let old = series([entry("20251101", 80)])
        #expect(old.points.isEmpty && old.latest?.weight == 80 && old.summary == "Logged Nov 1, 2025")
        #expect(series([], .all).latest == nil)
    }

    @Test func labelsDaysThenMonths() {
        #expect(series([]).dateLabels.map { DayKeys.key(for: $0) } == ["20260105", "20260112", "20260119", "20260126"])
        #expect(series([], .quarter).dateLabels.map { DayKeys.key(for: $0) } == ["20251201", "20260101"])
        #expect(series([entry("20210115", 80)], .all).dateLabels.count <= 6)
    }

    @Test func findsTheNearestPoint() throws {
        let series = series([entry("20260110", 80), entry("20260120", 79)])
        #expect(series.nearest(to: try #require(DayKeys.date(from: "20260114")))?.day == "20260110")
    }
}
