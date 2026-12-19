public enum OnboardingStep: Int, CaseIterable, Sendable {
    case sex, age, body, activity, goal, weightTarget, macros, health, ready, generating, targets
}

public struct OnboardingFlow: Equatable, Sendable {
    public var data: OnboardingData
    public private(set) var step = OnboardingStep.sex
    private var hasGenerated = false
    private let skipped: Set<OnboardingStep>

    public init(data: OnboardingData = OnboardingData(), skipping skipped: Set<OnboardingStep> = []) {
        (self.data, self.skipped) = (data, skipped)
    }

    public var canAdvance: Bool { Onboarding.canAdvance(step: step.rawValue, data: data) }
    public var visibleCount: Int { steps.count }
    public var visibleIndex: Int { steps.firstIndex(of: step) ?? 0 }
    private var steps: [OnboardingStep] {
        OnboardingStep.allCases.filter { !skipped.contains($0) && !($0 == .weightTarget && data.goal == .maintain) }
    }

    public mutating func advance() {
        let next = steps.first { $0.rawValue > step.rawValue && !(hasGenerated && Self.playOnce.contains($0)) }
        guard canAdvance, let next else { return }
        step = next
        if step == .weightTarget { data.seedWeightTarget() }
        if step == .targets { hasGenerated = true }
    }

    public mutating func goBack() {
        let previous = steps.last { $0.rawValue < step.rawValue && !(step == .targets && Self.playOnce.contains($0)) }
        guard step != .generating, let previous else { return }
        step = previous
    }

    private static let playOnce: Set<OnboardingStep> = [.ready, .generating]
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
