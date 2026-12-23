import NoteCalCore

public enum NutrientTarget: String, CaseIterable, Sendable {
    case kcal, protein, fat, carbs, fiber, sugar, sodium, potassium, water

    /// Tracked only when the user switches them on.
    public static let optional: [Self] = [.fiber, .sugar, .sodium, .potassium, .water]

    public var label: String { self == .kcal ? "Calories" : rawValue.capitalized }

    public var unit: String {
        switch self {
        case .kcal: "cal"
        case .sodium, .potassium: "mg"
        case .water: "L"
        default: "g"
        }
    }

    fileprivate var path: WritableKeyPath<ManualTargets, Double?> {
        switch self {
        case .kcal: \.kcal
        case .protein: \.protein
        case .fat: \.fat
        case .carbs: \.carbs
        case .fiber: \.fiber
        case .sugar: \.sugar
        case .sodium: \.sodium
        case .potassium: \.potassium
        case .water: \.water
        }
    }
}

/// What the Nutrition Targets form shows. Water is in liters here and stored in milliliters.
public struct NutritionTargetsDraft: Equatable, Sendable {
    public var enabled: Set<NutrientTarget>
    private var texts: [NutrientTarget: String] = [:]
    private let calculated: [NutrientTarget: Double]

    public init(goals: UserGoals) {
        calculated = [.kcal: goals.targetKcal, .protein: goals.targetProtein, .fat: goals.targetFat, .carbs: goals.targetCarbs,
                      .fiber: 25, .sugar: 50, .sodium: 2300, .potassium: 3500, .water: goals.sex == .female ? 2.7 : 3.7]
        let manual = goals.manualTargets ?? ManualTargets()
        enabled = Set(NutrientTarget.optional.filter { manual[keyPath: $0.path] != nil })
        reset()
        for target in NutrientTarget.allCases {
            guard let value = manual[keyPath: target.path] else { continue }
            texts[target] = NumberFormat.jsString(target == .water ? value / 1000 : NumberFormat.jsRound(value))
        }
    }

    public subscript(target: NutrientTarget) -> String {
        get { texts[target] ?? "" }
        set { texts[target] = newValue }
    }

    public var isModified: Bool { NutrientTarget.allCases.contains { isShown($0) && number($0) != calculated[$0] } }

    public func hasChanges(from goals: UserGoals) -> Bool {
        let stored = Self(goals: goals)
        return enabled != stored.enabled || NutrientTarget.allCases.contains { isShown($0) && number($0) != stored.number($0) }
    }

    public mutating func reset() { texts = calculated.mapValues(NumberFormat.jsString) }

    /// Leaves out macros that match the calculated ones, so they keep following the goals. Nil when nothing is left.
    public var manualTargets: ManualTargets? {
        var manual = ManualTargets()
        for target in NutrientTarget.allCases where isShown(target) {
            let value = number(target) ?? calculated[target]!
            if !NutrientTarget.optional.contains(target), value == calculated[target] { continue }
            manual[keyPath: target.path] = target == .water ? NumberFormat.jsRound(value * 1000) : value
        }
        return manual == ManualTargets() ? nil : manual
    }

    private func isShown(_ target: NutrientTarget) -> Bool { !NutrientTarget.optional.contains(target) || enabled.contains(target) }

    /// Nil for empty, zero and very long input.
    private func number(_ target: NutrientTarget) -> Double? {
        let text = WeightFormat.cleanInput(self[target])
        guard text.count <= 6, let value = Double(text), value > 0 else { return nil }
        return target == .water ? value : value.rounded(.down)
    }
}
