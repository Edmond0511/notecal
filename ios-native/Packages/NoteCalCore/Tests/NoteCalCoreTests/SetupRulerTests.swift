import Testing
@testable import NoteCalCore

private let rulerSteps: [SetupStep] = [.age, .height, .weight, .activity, .target]

@Suite struct SetupRulerTests {
    private let data = OnboardingData(sex: .male, age: 28, heightCm: 177.5, weightKg: 78.3, activity: .active, goal: .lose, targetWeightKg: 74.6, timelineWeeks: 13)

    @Test func spellsValuesInBothUnits() {
        var data = data
        #expect(rulerSteps.map(data.rulerText) == ["28", "178", "78", "3", "75"])
        (data.heightUnit, data.weightUnit) = (.imperial, .imperial)
        #expect(rulerSteps.map(data.rulerText) == ["28", "5'10\"", "173", "3", "164"])
        data.heightCm = 182
        #expect(data.rulerText(for: .height) == "6'0\"")
    }

    @Test func rangesFollowTheUnits() {
        var data = data
        #expect(data.ruler(for: .height) == SetupRuler(range: 120...230, spacing: 11, majorEvery: 10))
        #expect(data.ruler(for: .weight)?.range == 36...180)
        #expect(data.ruler(for: .target)?.range == data.targetWeightRange)
        (data.heightUnit, data.weightUnit) = (.imperial, .imperial)
        #expect(data.ruler(for: .height) == SetupRuler(range: 48...90, spacing: 20, majorEvery: 6))
        #expect(data.ruler(for: .weight)?.range == 80...400)
        #expect(data.ruler(for: .goal) == nil)
    }

    @Test func widensToIncludeAStoredValue() {
        var data = data
        (data.weightKg, data.heightCm) = (200, 110)
        #expect(data.ruler(for: .weight)?.range == 36...200)
        #expect(data.ruler(for: .height)?.range == 110...230)
    }

    @Test(arguments: [UnitSystem.metric, .imperial])
    func writesOnlyRealChanges(units: UnitSystem) {
        var data = data
        (data.heightUnit, data.weightUnit) = (units, units)
        let original = data
        for step in rulerSteps { data.setRulerValue(data.rulerValue(for: step), for: step) }
        #expect(data == original)
        for step in rulerSteps {
            let value = data.rulerValue(for: step) - 1
            data.setRulerValue(value, for: step)
            #expect(data.rulerValue(for: step) == value)
        }
        #expect(data.activity == .moderate)
    }

    @Test func losingStopsAtAHealthyWeight() {
        var data = data
        (data.heightCm, data.weightKg) = (170, 70)
        #expect(data.targetWeightRange == 54...69)
        data.weightUnit = .imperial
        #expect(data.targetWeightRange == 118...153)
        (data.weightUnit, data.weightKg) = (.metric, 54)
        #expect(data.targetWeightRange == 53...53)
        data.weightKg = 48
        #expect(data.targetWeightRange == 47...47)
        (data.heightCm, data.weightKg) = (nil, 70)
        #expect(data.targetWeightRange == 34...69)
        (data.heightCm, data.goal) = (170, .gain)
        #expect(data.targetWeightRange == 71...106)
    }
}
