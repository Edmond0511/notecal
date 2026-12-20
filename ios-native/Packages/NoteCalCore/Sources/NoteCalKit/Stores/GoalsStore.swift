import Foundation
import NoteCalCore
import SwiftData

@MainActor public struct GoalsStore {
    private let services: UserServices
    private var context: ModelContext { services.container.mainContext }

    public init?(session: AppSession) {
        guard let services = session.services else { return nil }
        self.services = services
    }

    public func current() throws -> UserGoals? { try record()?.value }

    /// Keeps the user's own manual targets when `goals` has none. Remove them with `setManualTargets(nil)`.
    public func setGoals(_ goals: UserGoals) async throws {
        var goals = goals
        goals.manualTargets = try goals.manualTargets ?? current().flatMap(Self.overrides)
        try await save(goals)
    }

    public func setManualTargets(_ targets: ManualTargets?) async throws {
        guard var goals = try current() ?? targets.map(Self.defaultGoals) else { return }
        goals.manualTargets = targets
        try await save(goals)
    }

    public func clearGoals() async throws {
        guard let record = try record() else { return }
        context.delete(record)
        try context.save()
        try await services.pusher.pushDelete(table: .userGoals, id: SyncPusher.goalsID)
    }

    /// Keeps the weight target when `weightTarget` is nil.
    public func updateProfile(sex: Sex, age: Double, heightCm: Double, weightKg: Double, activityLevel: ActivityLevel? = nil,
                              weightTarget: (kg: Double, weeks: Double)? = nil) async throws {
        guard let goals = try current() else { return }
        var input = goals.input
        (input.sex, input.age, input.activityLevel) = (sex, age, activityLevel ?? goals.activityLevel)
        // Smaller differences come from showing the stored value in other units.
        if abs(heightCm - goals.heightCm) > 0.1 { input.heightCm = NumberFormat.jsRound(heightCm * 10) / 10 }
        if abs(weightKg - goals.weightKg) > 0.05 { input.weightKg = NumberFormat.jsRound(weightKg * 10000) / 10000 }
        if let weightTarget { (input.targetWeightKg, input.timelineWeeks) = (weightTarget.kg, weightTarget.weeks) }
        guard input != goals.input else { return }
        var updated = GoalsCalculator.calculateGoals(input, now: .now)
        (updated.manualTargets, updated.createdAt) = (Self.overrides(in: goals), goals.createdAt)
        try await save(updated)
    }

    private func record() throws -> GoalsRecord? { try context.fetch(FetchDescriptor<GoalsRecord>()).first }

    private func save(_ goals: UserGoals) async throws {
        var goals = goals
        goals.updatedAt = .now
        if let record = try record() { record.update(from: goals) } else { context.insert(GoalsRecord(goals)) }
        try context.save()
        try await services.pusher.markDirty(table: .userGoals, id: SyncPusher.goalsID)
    }

    /// RN saved all four macros as manual even when only the water changed, so one equal to its calculated value is not an override.
    private static func overrides(in goals: UserGoals) -> ManualTargets? {
        guard var manual = goals.manualTargets else { return nil }
        if manual.kcal == goals.targetKcal { manual.kcal = nil }
        if manual.protein == goals.targetProtein { manual.protein = nil }
        if manual.fat == goals.targetFat { manual.fat = nil }
        if manual.carbs == goals.targetCarbs { manual.carbs = nil }
        return manual == ManualTargets() ? nil : manual
    }

    /// RN's placeholder profile for someone who sets targets before finishing the goals setup.
    private static func defaultGoals(for targets: ManualTargets) -> UserGoals {
        let input = UserGoalsInput(sex: .male, age: 30, heightCm: 175, weightKg: 70, activityLevel: .moderate, goalType: .maintain,
                                   proteinPreference: .standard, carbPreference: .standard)
        return UserGoals(input: input, bmr: 1700, tdee: 2000, targetKcal: targets.kcal ?? 2000, targetProtein: targets.protein ?? 150,
                         targetFat: targets.fat ?? 65, targetCarbs: targets.carbs ?? 200, createdAt: .now, updatedAt: .now)
    }
}
