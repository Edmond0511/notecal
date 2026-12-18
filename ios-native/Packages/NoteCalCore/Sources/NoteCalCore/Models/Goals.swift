import Foundation

public struct UserGoalsInput: Codable, Equatable, Sendable {
    public var sex: Sex
    public var age: Double
    public var heightCm: Double
    public var weightKg: Double
    public var activityLevel: ActivityLevel
    public var goalType: GoalType
    public var proteinPreference: MacroPreference?
    public var carbPreference: MacroPreference?
    public var targetWeightKg: Double?
    public var timelineWeeks: Double?

    public init(sex: Sex, age: Double, heightCm: Double, weightKg: Double, activityLevel: ActivityLevel, goalType: GoalType,
                proteinPreference: MacroPreference? = nil, carbPreference: MacroPreference? = nil,
                targetWeightKg: Double? = nil, timelineWeeks: Double? = nil) {
        (self.sex, self.age, self.heightCm, self.weightKg, self.activityLevel) = (sex, age, heightCm, weightKg, activityLevel)
        (self.goalType, self.proteinPreference, self.carbPreference) = (goalType, proteinPreference, carbPreference)
        (self.targetWeightKg, self.timelineWeeks) = (targetWeightKg, timelineWeeks)
    }
}

public struct ManualTargets: Codable, Equatable, Sendable {
    public var kcal, protein, fat, carbs, fiber, sugar, sodium, potassium, water: Double?

    public init(kcal: Double? = nil, protein: Double? = nil, fat: Double? = nil, carbs: Double? = nil, fiber: Double? = nil,
                sugar: Double? = nil, sodium: Double? = nil, potassium: Double? = nil, water: Double? = nil) {
        (self.kcal, self.protein, self.fat, self.carbs, self.fiber) = (kcal, protein, fat, carbs, fiber)
        (self.sugar, self.sodium, self.potassium, self.water) = (sugar, sodium, potassium, water)
    }
}

/// Flattens `UserGoalsInput` like the TS `extends`, so the JSON keys stay at the top level.
public struct UserGoals: Codable, Equatable, Sendable {
    public var sex: Sex
    public var age: Double
    public var heightCm: Double
    public var weightKg: Double
    public var activityLevel: ActivityLevel
    public var goalType: GoalType
    public var proteinPreference: MacroPreference?
    public var carbPreference: MacroPreference?
    public var targetWeightKg: Double?
    public var timelineWeeks: Double?
    public var bmr: Double
    public var tdee: Double
    public var targetKcal: Double
    public var targetProtein: Double
    public var targetFat: Double
    public var targetCarbs: Double
    public var manualTargets: ManualTargets?
    public var createdAt: Date
    public var updatedAt: Date

    public init(input: UserGoalsInput, bmr: Double, tdee: Double, targetKcal: Double, targetProtein: Double, targetFat: Double,
                targetCarbs: Double, manualTargets: ManualTargets? = nil, createdAt: Date, updatedAt: Date) {
        (sex, age, heightCm, weightKg, activityLevel) = (input.sex, input.age, input.heightCm, input.weightKg, input.activityLevel)
        (goalType, proteinPreference, carbPreference) = (input.goalType, input.proteinPreference, input.carbPreference)
        (targetWeightKg, timelineWeeks) = (input.targetWeightKg, input.timelineWeeks)
        (self.bmr, self.tdee, self.targetKcal, self.targetProtein) = (bmr, tdee, targetKcal, targetProtein)
        (self.targetFat, self.targetCarbs, self.manualTargets) = (targetFat, targetCarbs, manualTargets)
        (self.createdAt, self.updatedAt) = (createdAt, updatedAt)
    }

    public var input: UserGoalsInput {
        UserGoalsInput(sex: sex, age: age, heightCm: heightCm, weightKg: weightKg, activityLevel: activityLevel, goalType: goalType,
                       proteinPreference: proteinPreference, carbPreference: carbPreference,
                       targetWeightKg: targetWeightKg, timelineWeeks: timelineWeeks)
    }
}
