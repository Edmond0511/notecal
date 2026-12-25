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

extension OnboardingData {
    public init(goals: UserGoals, units: UnitSystem) {
        self.init(sex: goals.sex, age: Int(goals.age), heightCm: goals.heightCm, weightKg: goals.weightKg, heightUnit: units, weightUnit: units,
                  activity: goals.activityLevel, goal: goals.goalType, targetWeightKg: goals.targetWeightKg, timelineWeeks: goals.timelineWeeks,
                  proteinPreference: goals.proteinPreference ?? .standard, carbPreference: goals.carbPreference ?? .standard)
    }

    /// Nil until every required answer is given.
    public var goalsInput: UserGoalsInput? {
        guard let sex, let age, let heightCm, let weightKg, let activity, let goal else { return nil }
        // A target chosen before switching to maintain would still change the calories.
        let hasTarget = goal != .maintain
        return UserGoalsInput(sex: sex, age: Double(age), heightCm: heightCm, weightKg: weightKg, activityLevel: activity, goalType: goal,
                              proteinPreference: proteinPreference, carbPreference: carbPreference,
                              targetWeightKg: hasTarget ? targetWeightKg : nil, timelineWeeks: hasTarget ? timelineWeeks : nil)
    }
}
