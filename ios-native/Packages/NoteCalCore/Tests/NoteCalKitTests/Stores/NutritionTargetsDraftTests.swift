import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

struct NutritionTargetsDraftTests {
    private func goals(_ sex: Sex = .male, manual: ManualTargets? = nil) -> UserGoals {
        let input = UserGoalsInput(sex: sex, age: 30, heightCm: 180, weightKg: 80, activityLevel: .light, goalType: .maintain)
        return UserGoals(input: input, bmr: 1700, tdee: 2300, targetKcal: 2300, targetProtein: 128, targetFat: 64, targetCarbs: 303,
                         manualTargets: manual, createdAt: .now, updatedAt: .now)
    }

    @Test func startsFromTheCalculatedTargetsAndRNDefaults() {
        let draft = NutritionTargetsDraft(goals: goals())
        #expect(NutrientTarget.allCases.map { draft[$0] } == ["2300", "128", "64", "303", "25", "50", "2300", "3500", "3.7"])
        #expect(NutritionTargetsDraft(goals: goals(.female))[.water] == "2.7")
        #expect(draft.enabled.isEmpty && !draft.isModified && draft.manualTargets == nil)
    }

    @Test func showsStoredManualTargets() {
        let manual = ManualTargets(kcal: 1900, protein: 140, sodium: 2000, water: 2500)
        let draft = NutritionTargetsDraft(goals: goals(manual: manual))
        #expect([draft[.kcal], draft[.fat], draft[.water]] == ["1900", "64", "2.5"])
        #expect(draft.enabled == [.sodium, .water] && draft.isModified)
        #expect(draft.manualTargets == manual)
    }

    @Test func savesOnlyEditedMacrosAndEnabledNutrients() {
        var draft = NutritionTargetsDraft(goals: goals())
        draft[.kcal] = "2100"
        draft[.fiber] = "40"
        #expect(draft.manualTargets == ManualTargets(kcal: 2100))
        draft.enabled = [.fiber, .sugar, .water]
        draft[.water] = "2,5"
        #expect(draft.manualTargets == ManualTargets(kcal: 2100, fiber: 40, sugar: 50, water: 2500))
    }

    @Test func emptyOrZeroFallsBackToTheCalculatedValue() {
        var draft = NutritionTargetsDraft(goals: goals())
        (draft[.kcal], draft[.protein], draft[.fat]) = ("", "0", "99999999999")
        #expect(draft.isModified && draft.manualTargets == nil)
    }

    @Test func resetKeepsTheSwitches() {
        var draft = NutritionTargetsDraft(goals: goals(manual: ManualTargets(kcal: 1900, fiber: 40)))
        draft.reset()
        #expect(!draft.isModified && draft.enabled == [.fiber])
        #expect(draft.manualTargets == ManualTargets(fiber: 25))
    }

    @Test(arguments: [nil, ManualTargets(kcal: 1900.4, sodium: 2000, water: 2500), ManualTargets(kcal: 2300, protein: 128)])
    func hasNoChangesWhenOpened(manual: ManualTargets?) {
        let goals = goals(manual: manual)
        #expect(!NutritionTargetsDraft(goals: goals).hasChanges(from: goals))
    }

    @Test func editingAValueIsAChangeUntilUndone() {
        let goals = goals(manual: ManualTargets(kcal: 1900, water: 2500))
        var draft = NutritionTargetsDraft(goals: goals)
        for (target, edited, original) in [(NutrientTarget.kcal, "2000", "1900"), (.protein, "", "128"), (.water, "3", "2,5")] {
            draft[target] = edited
            #expect(draft.hasChanges(from: goals))
            draft[target] = original
            #expect(!draft.hasChanges(from: goals))
        }
    }

    @Test func switchingANutrientIsAChangeUntilUndone() {
        let goals = goals(manual: ManualTargets(fiber: 40))
        var draft = NutritionTargetsDraft(goals: goals)
        draft.enabled = [.fiber, .sugar]
        #expect(draft.hasChanges(from: goals))
        draft[.sugar] = "30"
        draft.enabled = [.fiber]
        #expect(!draft.hasChanges(from: goals))
        draft.enabled = []
        #expect(draft.hasChanges(from: goals))
    }

    @Test func resetIsAChangeOnlyWithStoredManualTargets() {
        for (manual, isChange) in [(ManualTargets(kcal: 1900), true), (ManualTargets(kcal: 0), true), (nil, false)] {
            let goals = goals(manual: manual)
            var draft = NutritionTargetsDraft(goals: goals)
            draft[.protein] = "150"
            draft.reset()
            #expect(draft.hasChanges(from: goals) == isChange)
        }
    }
}
