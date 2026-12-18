public struct OnboardingData: Codable, Equatable, Sendable {
    public var sex: Sex?
    public var age: Int?
    public var heightCm: Double?
    public var weightKg: Double?
    public var heightUnit: UnitSystem
    public var weightUnit: UnitSystem
    public var activity: ActivityLevel?
    public var goal: GoalType?
    public var targetWeightKg: Double?
    public var timelineWeeks: Double?
    public var proteinPreference: MacroPreference
    public var carbPreference: MacroPreference

    public init(sex: Sex? = nil, age: Int? = nil, heightCm: Double? = nil, weightKg: Double? = nil,
                heightUnit: UnitSystem = .metric, weightUnit: UnitSystem = .metric,
                activity: ActivityLevel? = nil, goal: GoalType? = nil, targetWeightKg: Double? = nil,
                timelineWeeks: Double? = nil, proteinPreference: MacroPreference = .standard,
                carbPreference: MacroPreference = .standard) {
        self.sex = sex
        self.age = age
        self.heightCm = heightCm
        self.weightKg = weightKg
        self.heightUnit = heightUnit
        self.weightUnit = weightUnit
        self.activity = activity
        self.goal = goal
        self.targetWeightKg = targetWeightKg
        self.timelineWeeks = timelineWeeks
        self.proteinPreference = proteinPreference
        self.carbPreference = carbPreference
    }
}

public enum Onboarding {
    public static func canAdvance(step: Int, data: OnboardingData) -> Bool {
        switch step {
        case 0:
            return data.sex != nil
        case 1:
            guard let age = data.age else { return false }
            return age >= 13 && age <= 100
        case 2:
            return (data.heightCm ?? 0) > 0 && (data.weightKg ?? 0) > 0
        case 3:
            return data.activity != nil
        case 4:
            return data.goal != nil
        case 5:
            guard let target = data.targetWeightKg, target > 0,
                  let weeks = data.timelineWeeks, weeks > 0,
                  let weight = data.weightKg else { return false }
            switch data.goal {
            case .lose: return target < weight
            case .gain: return target > weight
            default: return true
            }
        // Macro prefs, Apple Health (optional on iOS), ready bridge, generating, targets review.
        case 6...10:
            return true
        default:
            return false
        }
    }
}
