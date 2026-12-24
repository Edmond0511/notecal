import Testing
@testable import NoteCalCore

private func filled(_ goal: GoalType = .lose) -> OnboardingData {
    OnboardingData(sex: .male, age: 30, heightCm: 180, weightKg: 80, activity: .light, goal: goal, targetWeightKg: 75, timelineWeeks: 13)
}

private func walk(_ flow: inout OnboardingFlow) -> [OnboardingStep] {
    var steps = [flow.step]
    while flow.step != .targets, flow.canAdvance {
        flow.advance()
        steps.append(flow.step)
    }
    return steps
}

@Suite struct OnboardingFlowTests {
    @Test func loseVisitsEveryStepAndMaintainSkipsTheWeightTarget() {
        var lose = OnboardingFlow(data: filled()), maintain = OnboardingFlow(data: filled(.maintain))
        #expect(walk(&lose) == OnboardingStep.allCases)
        #expect(walk(&maintain) == OnboardingStep.allCases.filter { $0 != .weightTarget })
        #expect((lose.visibleIndex, lose.visibleCount) == (10, 11))
        #expect((maintain.visibleIndex, maintain.visibleCount) == (9, 10))
    }

    @Test func staysOnAnIncompleteStep() {
        var flow = OnboardingFlow()
        flow.advance()
        #expect(flow.step == .sex)
        flow.data.sex = .other
        flow.advance()
        #expect(flow.step == .age)
    }

    @Test func generatingPlaysOnceAndIsSkippedInBothDirections() {
        var flow = OnboardingFlow(data: filled(.maintain))
        _ = walk(&flow)
        flow.goBack()
        #expect(flow.step == .health)
        flow.advance()
        #expect(flow.step == .targets)
        flow.goBack()
        flow.goBack()
        #expect(flow.step == .macros)
        flow.goBack()
        #expect(flow.step == .goal)
    }

    @Test func cannotGoBackFromTheFirstOrTheGeneratingStep() {
        var flow = OnboardingFlow(data: filled())
        flow.goBack()
        #expect(flow.step == .sex)
        while flow.step != .generating { flow.advance() }
        flow.goBack()
        #expect(flow.step == .generating)
    }

    @Test func goalsSetupSkipsStepsInBothDirections() {
        var flow = OnboardingFlow(data: filled(.maintain), skipping: [.health, .ready])
        #expect(walk(&flow) == [.sex, .age, .body, .activity, .goal, .macros, .generating, .targets])
        #expect((flow.visibleIndex, flow.visibleCount) == (7, 8))
        flow.goBack()
        #expect(flow.step == .macros)
        flow.advance()
        #expect(flow.step == .targets)
    }

    @Test func startsFromExistingGoals() throws {
        let input = try #require(filled().goalsInput)
        let data = OnboardingData(goals: GoalsCalculator.calculateGoals(input, now: .now), units: .imperial)
        #expect(data.goalsInput == input)
        #expect(data.heightUnit == .imperial && data.weightUnit == .imperial)
    }

    @Test func seedsTheWeightTargetOnArrival() {
        var flow = OnboardingFlow(data: filled())
        flow.data.targetWeightKg = nil
        while flow.step != .weightTarget { flow.advance() }
        #expect(flow.data.targetWeightKg == 75 && flow.canAdvance)
    }

    @Test func goalsInputNeedsEveryAnswerAndDropsTheTargetWhenMaintaining() {
        #expect(OnboardingData(sex: .male, age: 30).goalsInput == nil)
        #expect(filled().goalsInput == UserGoalsInput(sex: .male, age: 30, heightCm: 180, weightKg: 80, activityLevel: .light, goalType: .lose,
                                                      proteinPreference: .standard, carbPreference: .standard, targetWeightKg: 75, timelineWeeks: 13))
        #expect(filled(.maintain).goalsInput?.targetWeightKg == nil && filled(.maintain).goalsInput?.timelineWeeks == nil)
    }
}

@Suite struct WeightTargetTests {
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

@Suite struct BodyDraftTests {
    @Test func readsBothUnits() {
        var draft = BodyDraft(filled())
        #expect([draft.cm, draft.feet, draft.inches, draft.weight] == ["180", "5", "11", "80"])
        #expect(draft.heightCm(.metric) == 180 && draft.heightCm(.imperial) == 180.3)
        #expect(draft.weightKg(.imperial) == GoalsCalculator.lbsToKg(80))
        (draft.feet, draft.inches) = ("", "70")
        #expect(draft.heightCm(.imperial) == 177.8)
        (draft.inches, draft.weight) = ("", "")
        #expect(draft.heightCm(.imperial) == nil && draft.weightKg(.metric) == nil)
    }

    @Test func ignoresUnitsInPastedTextAndRejectsHugeNumbers() {
        var draft = BodyDraft(OnboardingData())
        draft.weight = "72.5 kg"
        #expect(draft.weightKg(.metric) == 72.5)
        draft.weight = "99999999999999999999"
        #expect(draft.weightKg(.metric) == nil)
    }
}
