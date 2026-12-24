public struct SetupRuler: Equatable, Sendable {
    public var range: ClosedRange<Int>
    /// Points between ticks.
    public var spacing: Double
    public var majorEvery: Int

    public init(range: ClosedRange<Int>, spacing: Double, majorEvery: Int) {
        (self.range, self.spacing, self.majorEvery) = (range, spacing, majorEvery)
    }
}

/// Whole numbers in the person's units: years, inches or cm, lbs or kg, and the index of the activity level.
extension OnboardingData {
    public func ruler(for step: SetupStep) -> SetupRuler? {
        var ruler: SetupRuler
        switch step {
        case .age: ruler = SetupRuler(range: 13...100, spacing: 16, majorEvery: 5)
        case .height where heightUnit == .imperial: ruler = SetupRuler(range: 48...90, spacing: 20, majorEvery: 6)
        case .height: ruler = SetupRuler(range: 120...230, spacing: 11, majorEvery: 10)
        case .weight: ruler = SetupRuler(range: weightUnit == .imperial ? 80...400 : 36...180, spacing: 11, majorEvery: 10)
        case .activity: ruler = SetupRuler(range: 0...ActivityLevel.allCases.count - 1, spacing: 78, majorEvery: 1)
        case .target: ruler = SetupRuler(range: targetWeightRange, spacing: 11, majorEvery: 10)
        case .sex, .goal, .health, .loading, .results: return nil
        }
        if let value = storedValue(for: step) {
            ruler.range = min(ruler.range.lowerBound, value)...max(ruler.range.upperBound, value)
        }
        return ruler
    }

    public func rulerValue(for step: SetupStep) -> Int { storedValue(for: step) ?? seed(for: step) }

    /// Ignores the value already shown, so a converted height or weight is never rounded without a change.
    public mutating func setRulerValue(_ value: Int, for step: SetupStep) {
        guard value != storedValue(for: step) else { return }
        switch step {
        case .age: age = value
        case .height: heightCm = heightUnit == .imperial ? GoalsCalculator.feetInchesToCm(feet: 0, inches: Double(value)) : Double(value)
        case .weight: weightKg = weightUnit == .imperial ? GoalsCalculator.lbsToKg(Double(value)) : Double(value)
        case .activity: activity = ActivityLevel.allCases[value]
        case .target: targetWeight = value
        case .sex, .goal, .health, .loading, .results: break
        }
    }

    public func rulerText(for step: SetupStep) -> String {
        let value = rulerValue(for: step)
        return step == .height && heightUnit == .imperial ? "\(value / 12)'\(value % 12)\"" : String(value)
    }

    mutating func seedRulerValue(for step: SetupStep) {
        if storedValue(for: step) == nil { setRulerValue(seed(for: step), for: step) }
    }

    private func storedValue(for step: SetupStep) -> Int? {
        switch step {
        case .age: age
        case .height: heightCm.map { Int(NumberFormat.jsRound(heightUnit == .imperial ? $0 / 2.54 : $0)) }
        case .weight: weightKg.map { Int(NumberFormat.jsRound(weightUnit == .imperial ? GoalsCalculator.kgToLbs($0) : $0)) }
        case .activity: activity.flatMap(ActivityLevel.allCases.firstIndex)
        case .target: targetWeightKg.map { _ in targetWeight }
        case .sex, .goal, .health, .loading, .results: nil
        }
    }

    private func seed(for step: SetupStep) -> Int {
        switch step {
        case .age: 25
        case .height: heightUnit == .imperial ? 67 : 170
        case .weight: weightUnit == .imperial ? 154 : 70
        case .activity: 2
        case .target: targetWeightRange.lowerBound
        case .sex, .goal, .health, .loading, .results: 0
        }
    }
}
