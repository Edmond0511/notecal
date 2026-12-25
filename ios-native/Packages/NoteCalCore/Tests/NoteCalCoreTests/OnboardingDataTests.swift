import Testing
@testable import NoteCalCore

private func filled(_ goal: GoalType = .lose) -> OnboardingData {
    OnboardingData(sex: .male, age: 30, heightCm: 180, weightKg: 80, activity: .light, goal: goal, targetWeightKg: 75, timelineWeeks: 13)
}

@Suite struct OnboardingDataTests {
    @Test func startsFromExistingGoals() throws {
        let input = try #require(filled().goalsInput)
        let data = OnboardingData(goals: GoalsCalculator.calculateGoals(input, now: .now), units: .imperial)
        #expect(data.goalsInput == input)
        #expect(data.heightUnit == .imperial && data.weightUnit == .imperial)
    }

    @Test func goalsInputNeedsEveryAnswerAndDropsTheTargetWhenMaintaining() {
        #expect(OnboardingData(sex: .male, age: 30).goalsInput == nil)
        #expect(filled().goalsInput == UserGoalsInput(sex: .male, age: 30, heightCm: 180, weightKg: 80, activityLevel: .light, goalType: .lose,
                                                      proteinPreference: .standard, carbPreference: .standard, targetWeightKg: 75, timelineWeeks: 13))
        #expect(filled(.maintain).goalsInput?.targetWeightKg == nil && filled(.maintain).goalsInput?.timelineWeeks == nil)
    }
}
