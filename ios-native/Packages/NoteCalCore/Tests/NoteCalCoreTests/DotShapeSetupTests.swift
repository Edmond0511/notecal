import Testing
@testable import NoteCalCore

@Suite struct DotShapeSetupTests {
    private let data = OnboardingData(sex: .male, age: 28, heightCm: 177.8, weightKg: 78.5, heightUnit: .imperial, weightUnit: .imperial, activity: .moderate, goal: .lose, targetWeightKg: 74.8)

    @Test func answersBecomeShapes() {
        #expect(data.dotShape(for: .sex) == .sex(.male))
        #expect(data.dotShape(for: .age) == .number("28"))
        #expect(data.dotShape(for: .height) == .number("5'10\""))
        #expect(data.dotShape(for: .weight) == .number("173"))
        #expect(data.dotShape(for: .target) == .number("165"))
        #expect(data.dotShape(for: .activity) == .wave(amplitude: 36, slope: 0))
    }

    @Test(arguments: [(GoalType.lose, 1.0), (.maintain, 0), (.gain, -1)])
    func goalTiltsTheWave(goal: GoalType, slope: Double) {
        #expect(OnboardingData(goal: goal).dotShape(for: .goal) == .wave(amplitude: 9, slope: slope))
    }

    @Test func missingAnswersAreTheGlobe() {
        let empty = OnboardingData()
        for step in [SetupStep.sex, .goal, .health, .loading, .results] {
            #expect(empty.dotShape(for: step) == .globe)
        }
        #expect(DotShape.number("").kind == .globe)
    }

    @Test func activitySpeedsUpTheWave() {
        #expect(data.waveSpeed(for: .activity) == 3)
        #expect(data.waveSpeed(for: .goal) == 0.35)
        #expect(data.waveSpeed(for: .age) == 1.1)
    }
}
