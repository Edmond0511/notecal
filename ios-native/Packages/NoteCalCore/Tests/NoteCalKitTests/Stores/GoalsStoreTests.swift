import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let past = Date(timeIntervalSince1970: 1_768_465_800)

@MainActor @Suite(.stopsSessions) struct GoalsStoreTests {
    private let manual = ManualTargets(kcal: 1900, protein: 140, fat: 60, carbs: 190, water: 2700)

    private func goals(sex: Sex = .male, weightKg: Double = 80, manualTargets: ManualTargets? = nil) -> UserGoals {
        let input = UserGoalsInput(sex: sex, age: 30, heightCm: 180, weightKg: weightKg, activityLevel: .moderate, goalType: .lose,
                                   proteinPreference: .high, carbPreference: .low, targetWeightKg: 75, timelineWeeks: 20)
        var goals = GoalsCalculator.calculateGoals(input, now: past)
        goals.manualTargets = manualTargets
        return goals
    }

    private func store(_ fixture: AppSessionFixture) async throws -> GoalsStore {
        // A failing push keeps the dirty mark, however long the test takes.
        await fixture.remote.fail(with: URLError(.notConnectedToInternet))
        return try #require(GoalsStore(session: try await fixture.launch(as: userA)))
    }

    private func dirtyGoals(_ fixture: AppSessionFixture) throws -> [String] { try fixture.state(userA).dirty.user_goals }

    @Test func needsALaunchedSession() async {
        #expect(GoalsStore(session: await AppSessionFixture().makeSession()) == nil)
    }

    @Test func setGoalsStoresThemAndMarksThemDirty() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        #expect(try store.current() == nil)
        try await store.setGoals(goals())
        let saved = try #require(try store.current())
        #expect(saved.targetKcal == goals().targetKcal && saved.createdAt == past && saved.updatedAt > past)
        #expect(try dirtyGoals(fixture) == [SyncPusher.goalsID])
    }

    @Test func recalculatedGoalsKeepManualTargetsUnlessNewOnesArePassed() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.setGoals(goals(manualTargets: manual))
        try await store.setGoals(goals(weightKg: 78))
        #expect(try store.current()?.weightKg == 78)
        #expect(try store.current()?.manualTargets == manual)
        try await store.setGoals(goals(manualTargets: ManualTargets(kcal: 2100)))
        #expect(try store.current()?.manualTargets == ManualTargets(kcal: 2100))
    }

    /// RN stores all four macros as manual on every Nutrition Targets save, even when only the water changed.
    private func rnGoals(kcal: Double? = nil) -> UserGoals {
        var goals = goals()
        goals.manualTargets = ManualTargets(kcal: kcal ?? goals.targetKcal, protein: goals.targetProtein, fat: goals.targetFat,
                                            carbs: goals.targetCarbs, fiber: 25, water: 2700)
        return goals
    }

    @Test(arguments: [nil, 1900]) func setGoalsKeepsOnlyRealOverridesFromRN(kcal: Double?) async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.setGoals(rnGoals(kcal: kcal))
        try await store.setGoals(goals(weightKg: 78))
        #expect(try store.current()?.targetKcal == goals(weightKg: 78).targetKcal)
        #expect(try store.current()?.manualTargets == ManualTargets(kcal: kcal, fiber: 25, water: 2700))
    }

    @Test(arguments: [nil, 1900]) func updateProfileKeepsOnlyRealOverridesFromRN(kcal: Double?) async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.setGoals(rnGoals(kcal: kcal))
        try await store.updateProfile(sex: .male, age: 30, heightCm: 180, weightKg: 78)
        #expect(try store.current()?.targetKcal == goals(weightKg: 78).targetKcal)
        #expect(try store.current()?.manualTargets == ManualTargets(kcal: kcal, fiber: 25, water: 2700))
    }

    @Test func recalculatingDropsManualTargetsWithoutAnyOverride() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        let old = goals()
        try await store.setGoals(goals(manualTargets: ManualTargets(kcal: old.targetKcal, protein: old.targetProtein, fat: old.targetFat,
                                                                    carbs: old.targetCarbs)))
        try await store.setGoals(goals(weightKg: 78))
        #expect(try store.current()?.manualTargets == nil)
    }

    @Test func manualTargetsCanBeReplacedAndRemoved() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.setGoals(goals())
        try await store.setManualTargets(manual)
        #expect(try store.current()?.manualTargets == manual)
        #expect(try store.current()?.targetKcal == goals().targetKcal)
        try await store.setManualTargets(nil)
        #expect(try store.current()?.manualTargets == nil)
    }

    @Test func manualTargetsWithoutGoalsStartFromTheDefaultProfile() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.setManualTargets(nil)
        #expect(try store.current() == nil)
        try await store.setManualTargets(manual)
        let saved = try #require(try store.current())
        #expect(saved.input == UserGoalsInput(sex: .male, age: 30, heightCm: 175, weightKg: 70, activityLevel: .moderate,
                                              goalType: .maintain, proteinPreference: .standard, carbPreference: .standard))
        #expect([saved.bmr, saved.tdee, saved.targetKcal, saved.targetProtein, saved.targetFat, saved.targetCarbs]
            == [1700, 2000, 1900, 140, 60, 190])
        #expect(saved.manualTargets == manual)
        #expect(try dirtyGoals(fixture) == [SyncPusher.goalsID])
    }

    @Test func clearGoalsDeletesThemHereAndRemotely() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.clearGoals()
        #expect(await fixture.remote.tombstones.isEmpty)
        try await store.setGoals(goals())
        try await store.clearGoals()
        #expect(try store.current() == nil)
        #expect(try dirtyGoals(fixture).isEmpty)
        #expect(await fixture.remote.tombstones[.userGoals] == ["user_id": userA])
    }

    @Test func updateProfileRecalculatesAndKeepsManualTargets() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.setGoals(goals(manualTargets: manual))
        try await store.updateProfile(sex: .other, age: 41, heightCm: 172.04, weightKg: 79.123456, activityLevel: .light)
        var input = goals().input
        (input.sex, input.age, input.heightCm, input.weightKg, input.activityLevel) = (.other, 41, 172, 79.1235, .light)
        let saved = try #require(try store.current())
        var expected = GoalsCalculator.calculateGoals(input, now: past)
        (expected.manualTargets, expected.updatedAt) = (manual, saved.updatedAt)
        #expect(saved == expected)
        #expect(saved.updatedAt > past)
    }

    @Test func updateProfileCanMoveTheWeightTarget() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.setGoals(goals())
        try await store.updateProfile(sex: .male, age: 30, heightCm: 180, weightKg: 74, weightTarget: (kg: 70, weeks: 13))
        let saved = try #require(try store.current())
        #expect(saved.weightKg == 74 && saved.targetWeightKg == 70 && saved.timelineWeeks == 13)
        #expect(saved.targetKcal < saved.tdee)
    }

    @Test func updateProfileWithoutARealChangeWritesNothing() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.updateProfile(sex: .male, age: 30, heightCm: 180, weightKg: 80)
        #expect(try store.current() == nil)
        try await store.setGoals(goals())
        let before = try store.current()
        try await store.updateProfile(sex: .male, age: 30, heightCm: 180.05, weightKg: 80.04)
        #expect(try store.current() == before)
    }

    @Test func editsBuildOnGoalsPulledBySync() async throws {
        let fixture = await AppSessionFixture(), session = try await fixture.launch(as: userA)
        let store = try #require(GoalsStore(session: session))
        try await store.setGoals(goals())
        let container = try #require(session.container)
        // A screen's `@Query` keeps the main context's copy alive like this.
        let shown = try #require(try container.mainContext.fetch(FetchDescriptor<GoalsRecord>()).first)
        #expect(shown.manualTargets == nil)
        let background = ModelContext(container)
        try background.fetch(FetchDescriptor<GoalsRecord>()).first?.manualTargets = manual
        try background.save()
        try await store.updateProfile(sex: .female, age: 30, heightCm: 180, weightKg: 80)
        #expect(try store.current()?.sex == .female)
        #expect(try store.current()?.manualTargets == manual)
        #expect(shown.manualTargets == manual)
    }
}
