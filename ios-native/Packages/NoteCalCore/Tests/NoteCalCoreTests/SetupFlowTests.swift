import Testing
@testable import NoteCalCore

private func filled(_ goal: GoalType = .lose) -> OnboardingData {
    OnboardingData(sex: .male, age: 30, heightCm: 180, weightKg: 80, activity: .light, goal: goal, targetWeightKg: goal == .gain ? 85 : 75, timelineWeeks: 13)
}

private func walk(_ flow: inout SetupFlow) -> [SetupStep] {
    var steps = [flow.step]
    while flow.step != .results, flow.canAdvance {
        flow.advance()
        steps.append(flow.step)
    }
    return steps
}

@Suite struct SetupFlowTests {
    @Test(arguments: GoalType.allCases, [true, false])
    func visitsOnlyTheStepsThatApply(goal: GoalType, includesHealth: Bool) {
        var flow = SetupFlow(data: filled(goal), includesHealth: includesHealth)
        #expect(walk(&flow) == SetupStep.allCases.filter { !($0 == .target && goal == .maintain) && !($0 == .health && !includesHealth) })
        #expect(flow.data == filled(goal))
    }

    @Test func sexAndGoalNeedAPick() {
        var flow = SetupFlow(includesHealth: false)
        flow.advance()
        #expect(flow.step == .sex)
        flow.data.sex = .other
        #expect(walk(&flow).last == .goal)
        flow.data.goal = .lose
        #expect(walk(&flow).last == .results)
    }

    @Test(arguments: [(12, false), (13, true), (100, true), (101, false)])
    func checksTheAge(age: Int, expected: Bool) {
        var flow = SetupFlow(data: filled(), includesHealth: false)
        flow.advance()
        flow.data.age = age
        #expect(flow.canAdvance == expected)
    }

    @Test func loadingPlaysOnceAndIsSkippedInBothDirections() {
        var flow = SetupFlow(data: filled(.maintain), includesHealth: true)
        _ = walk(&flow)
        flow.goBack()
        #expect(flow.step == .health)
        flow.goBack()
        #expect(flow.step == .goal)
        flow.data.goal = .lose
        #expect(walk(&flow) == [.goal, .target, .health, .results])
    }

    @Test func cannotGoBackFromTheFirstOrTheLoadingStep() {
        var flow = SetupFlow(data: filled(), includesHealth: false)
        flow.goBack()
        #expect(flow.step == .sex && !flow.canGoBack)
        while flow.step != .loading { flow.advance() }
        flow.goBack()
        #expect(flow.step == .loading && !flow.canGoBack)
    }

    @Test(arguments: [(UnitSystem.metric, 170.0, 70.0, 65.0), (.imperial, 170.2, GoalsCalculator.lbsToKg(154), GoalsCalculator.lbsToKg(149))])
    func seedsMissingAnswers(units: UnitSystem, heightCm: Double, weightKg: Double, targetKg: Double) {
        var flow = SetupFlow(data: OnboardingData(sex: .female, heightUnit: units, weightUnit: units, goal: .lose), includesHealth: false)
        #expect(walk(&flow).last == .results)
        #expect(flow.data == OnboardingData(sex: .female, age: 25, heightCm: heightCm, weightKg: weightKg, heightUnit: units, weightUnit: units,
                                            activity: .moderate, goal: .lose, targetWeightKg: targetKg, timelineWeeks: 13))
    }

    @Test func progressFillsOverTheVisibleSteps() {
        var flow = SetupFlow(data: filled(.maintain), includesHealth: false)
        #expect(flow.progress == 0.12)
        flow.advance()
        #expect(abs(flow.progress - (0.12 + 0.88 / 7)) < 1e-9)
        _ = walk(&flow)
        #expect(flow.progress == 1)
    }

    @Test(arguments: [(0, SetupLoading.answers), (1.14, .answers), (1.15, .rest), (2.09, .rest), (2.1, .week), (3.04, .week), (3.05, .target), (4, .target)])
    func loadingPhasesStartOnTime(elapsed: Double, expected: SetupLoading) {
        #expect(SetupLoading(elapsed: elapsed) == expected)
    }
}
