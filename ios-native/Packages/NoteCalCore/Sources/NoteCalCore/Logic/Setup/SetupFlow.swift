public enum SetupStep: Int, CaseIterable, Sendable {
    case sex, age, height, weight, activity, goal, target, health, loading, results
}

public struct SetupFlow: Equatable, Sendable {
    public var data: OnboardingData
    public private(set) var step = SetupStep.sex
    private var hasLoaded = false
    private let includesHealth: Bool

    public init(data: OnboardingData = OnboardingData(), includesHealth: Bool) {
        (self.data, self.includesHealth) = (data, includesHealth)
    }

    public var canAdvance: Bool {
        switch step {
        case .sex: data.sex != nil
        case .age: data.age.map { (13...100).contains($0) } ?? false
        case .height: data.heightCm != nil
        case .weight: data.weightKg != nil
        case .activity: data.activity != nil
        case .goal: data.goal != nil
        case .target: Onboarding.canAdvance(step: OnboardingStep.weightTarget.rawValue, data: data)
        case .health, .loading, .results: true
        }
    }

    public var canGoBack: Bool { step != .sex && step != .loading }

    public var progress: Double {
        let steps = steps
        return 0.12 + 0.88 * Double(steps.firstIndex(of: step) ?? 0) / Double(steps.count - 1)
    }

    private var steps: [SetupStep] {
        SetupStep.allCases.filter { !($0 == .health && !includesHealth) && !($0 == .target && data.goal == .maintain) }
    }

    public mutating func advance() {
        let next = steps.first { $0.rawValue > step.rawValue && !(hasLoaded && $0 == .loading) }
        guard canAdvance, let next else { return }
        step = next
        if step == .results { hasLoaded = true }
        if step == .target { data.seedWeightTarget() } else { data.seedRulerValue(for: step) }
    }

    public mutating func goBack() {
        guard canGoBack, let previous = steps.last(where: { $0.rawValue < step.rawValue && $0 != .loading }) else { return }
        step = previous
    }
}
