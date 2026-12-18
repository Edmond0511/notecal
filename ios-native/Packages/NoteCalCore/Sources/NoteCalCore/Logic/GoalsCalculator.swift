import Foundation

public enum GoalsCalculator {
    private static let activityMultipliers: [ActivityLevel: Double] = [
        .sedentary: 1.2, .light: 1.375, .moderate: 1.55, .active: 1.725, .extra_active: 1.9,
    ]
    // Used when no weight target is set.
    private static let goalAdjustments: [GoalType: Double] = [.lose: -500, .maintain: 0, .gain: 300]
    private static let proteinMultipliers: [GoalType: Double] = [.lose: 2.0, .maintain: 1.6, .gain: 1.8]
    private static let proteinPrefAdjustments: [MacroPreference: Double] = [.low: -0.4, .standard: 0, .high: 0.2]
    private static let fatPercentage: [MacroPreference: Double] = [.low: 35, .standard: 25, .high: 20]
    private static let minCalories: [Sex: Double] = [.male: 1500, .female: 1200, .other: 1350]
    private static let maxProteinG = 220.0
    private static let minCarbsG = 50.0
    private static let lbsPerKg = 1 / 0.45359237

    /// Mifflin-St Jeor. `other` uses the average of the male and female offsets.
    public static func calculateBMR(sex: Sex, weightKg: Double, heightCm: Double, age: Double) -> Double {
        let base = 10 * weightKg + 6.25 * heightCm - 5 * age
        switch sex {
        case .male: return NumberFormat.jsRound(base + 5)
        case .female: return NumberFormat.jsRound(base - 161)
        case .other: return NumberFormat.jsRound(base - 78)
        }
    }

    public static func calculateTDEE(bmr: Double, activityLevel: ActivityLevel) -> Double {
        NumberFormat.jsRound(bmr * activityMultipliers[activityLevel]!)
    }

    /// 7700 kcal per kg. Unclamped: the floor in calculateTargetCalories keeps targets safe.
    public static func calculateGoalAdjustment(currentWeightKg: Double, targetWeightKg: Double, timelineWeeks: Double) -> Double {
        let weeklyChangeKg = (targetWeightKg - currentWeightKg) / timelineWeeks
        return NumberFormat.jsRound(weeklyChangeKg * 7700 / 7)
    }

    public static func calculateTargetCalories(tdee: Double, goalType: GoalType, sex: Sex, targetWeightKg: Double? = nil,
                                               currentWeightKg: Double? = nil, timelineWeeks: Double? = nil) -> Double {
        let adjustment: Double
        if let targetWeightKg, let currentWeightKg, let timelineWeeks, timelineWeeks > 0 {
            adjustment = calculateGoalAdjustment(currentWeightKg: currentWeightKg, targetWeightKg: targetWeightKg, timelineWeeks: timelineWeeks)
        } else {
            adjustment = goalAdjustments[goalType]!
        }
        return max(tdee + adjustment, minCalories[sex]!)
    }

    /// Protein anchored to body weight, fat as a percentage with a floor, carbs fill the rest.
    public static func calculateMacros(targetKcal: Double, goalType: GoalType, weightKg: Double,
                                       proteinPref: MacroPreference = .standard,
                                       carbPref: MacroPreference = .standard) -> (protein: Double, fat: Double, carbs: Double) {
        var proteinG = NumberFormat.jsRound(weightKg * (proteinMultipliers[goalType]! + proteinPrefAdjustments[proteinPref]!))
        proteinG = min(proteinG, maxProteinG)

        let fatFromPct = NumberFormat.jsRound(targetKcal * (fatPercentage[carbPref]! / 100) / 9)
        let fatFloor = NumberFormat.jsRound(weightKg * 0.8)
        var fatG = max(fatFromPct, fatFloor)

        var carbsG = NumberFormat.jsRound((targetKcal - proteinG * 4 - fatG * 9) / 4)

        // Below the carb minimum: drop fat to 20% first, then cut protein.
        if carbsG < minCarbsG {
            fatG = max(NumberFormat.jsRound(targetKcal * 0.20 / 9), fatFloor)
            carbsG = NumberFormat.jsRound((targetKcal - proteinG * 4 - fatG * 9) / 4)
            if carbsG < minCarbsG {
                let calForProtein = targetKcal - fatG * 9 - minCarbsG * 4
                proteinG = max(NumberFormat.jsRound(calForProtein / 4), 0)
                carbsG = minCarbsG
            }
        }
        return (proteinG, fatG, carbsG)
    }

    public static func calculateGoals(_ input: UserGoalsInput, now: Date) -> UserGoals {
        var input = input
        input.proteinPreference = input.proteinPreference ?? .standard
        input.carbPreference = input.carbPreference ?? .standard

        let bmr = calculateBMR(sex: input.sex, weightKg: input.weightKg, heightCm: input.heightCm, age: input.age)
        let tdee = calculateTDEE(bmr: bmr, activityLevel: input.activityLevel)
        let targetKcal = calculateTargetCalories(tdee: tdee, goalType: input.goalType, sex: input.sex,
                                                 targetWeightKg: input.targetWeightKg, currentWeightKg: input.weightKg,
                                                 timelineWeeks: input.timelineWeeks)
        let macros = calculateMacros(targetKcal: targetKcal, goalType: input.goalType, weightKg: input.weightKg,
                                     proteinPref: input.proteinPreference!, carbPref: input.carbPreference!)
        return UserGoals(input: input, bmr: bmr, tdee: tdee, targetKcal: targetKcal, targetProtein: macros.protein,
                         targetFat: macros.fat, targetCarbs: macros.carbs, createdAt: now, updatedAt: now)
    }

    public static func feetInchesToCm(feet: Double, inches: Double) -> Double {
        NumberFormat.jsRound((feet * 12 + inches) * 2.54 * 10) / 10
    }

    public static func cmToFeetInches(_ cm: Double) -> (feet: Int, inches: Int) {
        let totalInches = cm / 2.54
        let feet = Int((totalInches / 12).rounded(.down))
        let inches = Int(NumberFormat.jsRound(totalInches.truncatingRemainder(dividingBy: 12)))
        return (feet, inches == 12 ? 0 : inches)
    }

    public static func lbsToKg(_ lbs: Double) -> Double { lbs * 0.45359237 }

    public static func kgToLbs(_ kg: Double) -> Double { kg * lbsPerKg }

    public static func getActivityLevelDescription(_ level: ActivityLevel) -> (title: String, description: String) {
        switch level {
        case .sedentary: return ("Sedentary", "Office job, mostly sitting")
        case .light: return ("Light Activity", "Exercise 1-3 days OR standing job")
        case .moderate: return ("Moderately Active", "Moderate exercise 3-5 days/week")
        case .active: return ("Very Active", "Hard exercise 6-7 days/week")
        case .extra_active: return ("Extra Active", "Physical job + daily exercise")
        }
    }

    public static func getGoalTypeDescription(_ goal: GoalType) -> (title: String, description: String, weeklyChange: String) {
        switch goal {
        case .lose: return ("Lose Weight", "Calorie deficit to lose weight", "Set your own target")
        case .maintain: return ("Maintain", "Keep current weight", "Weight stable")
        case .gain: return ("Gain Weight", "Calorie surplus to build muscle", "Set your own target")
        }
    }

    public static func calculateBMI(weightKg: Double, heightCm: Double) -> Double {
        let heightM = heightCm / 100
        return NumberFormat.jsRound(weightKg / (heightM * heightM) * 10) / 10
    }

    public static func getBMICategory(_ bmi: Double) -> (label: String, color: String) {
        if bmi < 18.5 { return ("Underweight", "#3B82F6") }
        if bmi < 25 { return ("Normal", "#22C55E") }
        if bmi < 30 { return ("Overweight", "#F97316") }
        return ("Obese", "#EF4444")
    }
}
