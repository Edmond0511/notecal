public enum OnboardingStep: Int, CaseIterable, Sendable {
    case sex, age, body, activity, goal, weightTarget, macros, health, ready, generating, targets
}

public struct OnboardingFlow: Equatable, Sendable {
    public var data: OnboardingData
    public private(set) var step = OnboardingStep.sex
    private var hasGenerated = false

    public init(data: OnboardingData = OnboardingData()) { self.data = data }

    public var canAdvance: Bool { Onboarding.canAdvance(step: step.rawValue, data: data) }
    public var visibleCount: Int { OnboardingStep.allCases.count - (skipsWeightTarget ? 1 : 0) }
    public var visibleIndex: Int { step.rawValue - (skipsWeightTarget && step.rawValue > OnboardingStep.weightTarget.rawValue ? 1 : 0) }
    private var skipsWeightTarget: Bool { data.goal == .maintain }

    public mutating func advance() {
        guard canAdvance, let next = OnboardingStep(rawValue: step.rawValue + 1) else { return }
        switch step {
        case .goal where skipsWeightTarget: step = .macros
        case .health where hasGenerated: step = .targets
        default: step = next
        }
        if step == .weightTarget { data.seedWeightTarget() }
        if step == .targets { hasGenerated = true }
    }

    public mutating func goBack() {
        guard step != .generating, let previous = OnboardingStep(rawValue: step.rawValue - 1) else { return }
        switch step {
        case .macros where skipsWeightTarget: step = .goal
        case .targets: step = .health
        default: step = previous
        }
    }
}

extension OnboardingData {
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
