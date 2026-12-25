import Foundation
import Testing
@testable import NoteCalCore

private struct WeightTargetCase: Decodable {
    let data: OnboardingData
    let out: Bool
}

private func filled(_ goal: GoalType = .lose) -> OnboardingData {
    OnboardingData(sex: .male, age: 30, heightCm: 180, weightKg: 80, activity: .light, goal: goal, targetWeightKg: 75, timelineWeeks: 13)
}

@Suite struct WeightTargetTests {
    @Test func validityMatchesRNFixtures() throws {
        let url = try #require(Bundle.module.url(forResource: "weightTarget", withExtension: "json", subdirectory: "Fixtures"))
        let cases = try JSONDecoder().decode([WeightTargetCase].self, from: Data(contentsOf: url))
        #expect(cases.count == 22)
        for c in cases {
            #expect(c.data.hasValidWeightTarget == c.out, "\(c.data)")
        }
    }

    @Test func rangesMatchRN() {
        var data = filled()
        #expect(data.targetWeightRange == 60...79)
        data.goal = .gain
        #expect(data.targetWeightRange == 81...116)
        data.weightUnit = .imperial
        #expect(data.targetWeightRange == 177...256)
        (data.goal, data.weightKg, data.weightUnit) = (.lose, 2, .metric)
        #expect(data.targetWeightRange == 1...1)
    }

    @Test func seedsFiveUnitsAwayOverThreeMonthsAndKeepsValidAnswers() {
        var data = filled()
        (data.targetWeightKg, data.timelineWeeks) = (nil, nil)
        data.seedWeightTarget()
        #expect(data.targetWeightKg == 75 && data.timelineWeeks == 13 && data.timelineMonths == 3)
        data.targetWeightKg = 70
        data.seedWeightTarget()
        #expect(data.targetWeightKg == 70)
        data.goal = .gain
        data.seedWeightTarget()
        #expect(data.targetWeightKg == 85)
    }

    @Test(arguments: [(GoalType.lose, 75.1, false), (.lose, 75, true), (.lose, 74, true), (.gain, 74, false), (.gain, 76, true), (.maintain, 70, false)])
    func noticesAReachedTarget(goal: GoalType, weightKg: Double, expected: Bool) {
        var data = filled(goal)
        data.weightKg = weightKg
        #expect(data.hasReachedWeightTarget == expected)
        data.seedWeightTarget()
        #expect(!data.hasReachedWeightTarget)
        data.targetWeightKg = nil
        #expect(!data.hasReachedWeightTarget)
    }

    @Test func weeklyRateFollowsTheUnit() {
        var data = filled()
        #expect(data.weeklyRate == "0.38 kg/week")
        data.weightUnit = .imperial
        #expect(data.weeklyRate == "0.8 lbs/week")
        data.timelineWeeks = nil
        #expect(data.weeklyRate == nil)
    }

    @Test func warnsWhenTheDailyTargetFallsBelowTheFloor() {
        var data = filled()
        #expect(data.paceWarning == nil)
        data.timelineWeeks = 4
        #expect(data.paceWarning == "We recommend a longer timeline to keep daily intake sustainable.")
    }
}
