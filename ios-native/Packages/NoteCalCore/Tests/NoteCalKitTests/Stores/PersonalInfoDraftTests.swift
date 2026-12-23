import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

struct PersonalInfoDraftTests {
    private let goals = GoalsCalculator.calculateGoals(
        UserGoalsInput(sex: .male, age: 30, heightCm: 182, weightKg: 79.1235, activityLevel: .light, goalType: .maintain), now: .now)

    private func draft(_ units: UnitSystem = .metric) -> PersonalInfoDraft { PersonalInfoDraft(goals: goals, profile: nil, units: units) }

    @Test func showsTheStoredValuesInBothUnits() {
        var draft = draft()
        #expect([draft.age, draft.cm, draft.weight] == ["30", "182", "79.1"])
        (draft.heightUnit, draft.weightUnit) = (.imperial, .imperial)
        #expect([draft.feet, draft.inches, draft.weight] == ["6", "0", "174.4"])
    }

    @Test func showingOtherUnitsIsNotAChange() {
        var draft = draft(.imperial)
        (draft.feet, draft.inches, draft.weight) = (draft.feet, draft.inches, draft.weight)
        #expect(!draft.hasMetricChanges(from: goals))
        draft.heightUnit = .metric
        #expect(draft.heightCm == 182 && draft.weightKg == 79.1235)
    }

    @Test func typedValuesReplaceTheStoredOnes() {
        var draft = draft()
        (draft.cm, draft.weight) = ("180,5", "72,5")
        #expect(draft.heightCm == 180.5 && draft.weightKg == 72.5 && draft.hasMetricChanges(from: goals))
        draft.heightUnit = .imperial
        (draft.feet, draft.inches) = ("", "70")
        #expect(draft.heightCm == 177.8)
        draft.inches = ""
        #expect(draft.heightCm == nil)
        draft.weight = "999999999999999999999"
        #expect(draft.weightKg == nil)
        #expect(draft.bmi == nil)
    }

    @Test func validates() {
        var draft = draft()
        #expect(draft.validationError == nil)
        draft.weight = "0"
        #expect(draft.validationError == "Enter a valid weight")
        draft.cm = ""
        #expect(draft.validationError == "Enter a valid height")
        for age in ["12", "101", ""] {
            draft.age = age
            #expect(draft.validationError == "Age must be between 13 and 100")
        }
    }

    @Test func bmiFollowsWhatIsTyped() {
        var draft = draft()
        #expect(draft.bmi == 23.9)
        draft.weight = "90"
        #expect(draft.bmi == 27.2)
        draft.cm = "5"
        #expect(draft.bmi == nil && draft.validationError == "Enter a valid height")
        (draft.cm, draft.weight) = ("180", "7")
        #expect(draft.bmi == nil && draft.validationError == "Enter a valid weight")
    }

    @Test func comparesTrimmedNames() {
        var draft = PersonalInfoDraft(goals: goals, profile: UserProfile(firstName: "Ada", lastName: ""), units: .metric)
        draft.firstName = " Ada "
        #expect(!draft.hasNameChanges(from: UserProfile(firstName: "Ada", lastName: "")))
        draft.firstName = ""
        #expect(draft.hasNameChanges(from: UserProfile(firstName: "Ada", lastName: "")) && !draft.hasNameChanges(from: nil))
    }
}
