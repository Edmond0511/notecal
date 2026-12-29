import Testing
@testable import NoteCalCore

@Suite struct DotShapeSetupTests {
    @Test(arguments: [(GoalType.lose, 1.0), (.maintain, 0), (.gain, -1)])
    func goalTiltsTheSea(goal: GoalType, slope: Double) {
        #expect(OnboardingData(goal: goal).sea(for: .goal).slope == slope)
    }

    @Test func largerAnswersMakeHigherWater() {
        #expect(OnboardingData(age: 80).sea(for: .age).amplitude > OnboardingData(age: 20).sea(for: .age).amplitude)
        #expect(OnboardingData().sea(for: .health) == .calm)
    }

    @Test func activityLeavesTheLevelToTheRuler() {
        #expect(OnboardingData(activity: .light).sea(for: .activity) == OnboardingData(activity: .active).sea(for: .activity))
    }

    @Test func everyResultSendsARing() {
        #expect(SetupLoading.allCases.map { OnboardingData(goal: .lose).sea(for: $0).sendsRing } == [false, true, true, true])
    }
}
