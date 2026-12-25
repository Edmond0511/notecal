import Foundation

public struct UserGoalsRow: Codable, Equatable, Sendable {
    /// Removed types the DB still allows, mapped as RN GoalsWizard does.
    private static let legacyGoalTypes = ["lose_fast": "lose", "gain_fast": "gain"]
    public var userID, sex: String
    public var age, heightCm, weightKg: Numeric
    /// No longer modeled locally; RN writes null too.
    @Nullable public var bodyFatPercentage: Numeric? = nil
    public var activityLevel, goalType: String
    @Nullable public var proteinPreference: String?
    @Nullable public var carbPreference: String?
    @Nullable public var preferredUnits: String?
    public var bmr, tdee, targetKcal, targetProtein, targetFat, targetCarbs: Numeric
    @Nullable public var manualTargets: JSONColumn?
    @Nullable public var targetWeightKg: Numeric?
    @Nullable public var timelineWeeks: Numeric?
    public var createdAt, updatedAt: Date
    @Nullable public var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case sex, age, bmr, tdee, userID = "user_id", heightCm = "height_cm", weightKg = "weight_kg"
        case bodyFatPercentage = "body_fat_percentage", activityLevel = "activity_level", goalType = "goal_type"
        case proteinPreference = "protein_preference", carbPreference = "carb_preference", preferredUnits = "preferred_units"
        case targetKcal = "target_kcal", targetProtein = "target_protein", targetFat = "target_fat", targetCarbs = "target_carbs"
        case manualTargets = "manual_targets", targetWeightKg = "target_weight_kg", timelineWeeks = "timeline_weeks"
        case createdAt = "created_at", updatedAt = "updated_at", deletedAt = "deleted_at"
    }

    public init(_ value: UserGoals, preferredUnits: UnitSystem, userID: String, now _: Date = .now) throws {
        (self.userID, sex, age) = (userID, value.sex.rawValue, Numeric(value.age))
        (heightCm, weightKg) = (Numeric(value.heightCm), Numeric(value.weightKg))
        (activityLevel, goalType) = (value.activityLevel.rawValue, value.goalType.rawValue)
        proteinPreference = (value.proteinPreference ?? .standard).rawValue
        carbPreference = (value.carbPreference ?? .standard).rawValue
        self.preferredUnits = preferredUnits.rawValue
        (bmr, tdee, targetKcal) = (Numeric(value.bmr), Numeric(value.tdee), Numeric(value.targetKcal))
        (targetProtein, targetFat, targetCarbs) = (Numeric(value.targetProtein), Numeric(value.targetFat), Numeric(value.targetCarbs))
        manualTargets = try value.manualTargets.map { try JSONColumn($0) }
        targetWeightKg = value.targetWeightKg.map(Numeric.init)
        timelineWeeks = value.timelineWeeks.map { Numeric(NumberFormat.jsRound($0)) }
        (createdAt, updatedAt) = (value.createdAt, value.updatedAt)
    }

    public func value() throws -> UserGoals {
        let input = UserGoalsInput(
            sex: try enumValue(sex, CodingKeys.sex), age: age.value, heightCm: heightCm.value, weightKg: weightKg.value,
            activityLevel: try enumValue(activityLevel, CodingKeys.activityLevel),
            goalType: try enumValue(Self.legacyGoalTypes[goalType] ?? goalType, CodingKeys.goalType),
            proteinPreference: try proteinPreference.map { try enumValue($0, CodingKeys.proteinPreference) } ?? .standard,
            carbPreference: try carbPreference.map { try enumValue($0, CodingKeys.carbPreference) } ?? .standard,
            targetWeightKg: targetWeightKg?.value, timelineWeeks: timelineWeeks?.value)
        return UserGoals(input: input, bmr: bmr.value, tdee: tdee.value, targetKcal: targetKcal.value,
                         targetProtein: targetProtein.value, targetFat: targetFat.value, targetCarbs: targetCarbs.value,
                         manualTargets: try manualTargets?.decode(ManualTargets.self), createdAt: createdAt, updatedAt: updatedAt)
    }

    /// Belongs in `AppSettings`, so it is read separately from `value()`.
    public func unitSystem() throws -> UnitSystem {
        try preferredUnits.map { try enumValue($0, CodingKeys.preferredUnits) } ?? .metric
    }
}
