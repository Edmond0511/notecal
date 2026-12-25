/// The weight target step. Whole numbers are in the user's weight unit.
extension OnboardingData {
    public static let timelineMonthRange = 1...18
    private static let weeksPerMonth = 52.0 / 12
    private static let defaultMonths = 3

    public var weightUnitLabel: String { weightUnit == .imperial ? "lbs" : "kg" }

    public var targetWeightRange: ClosedRange<Int> {
        let current = displayed(weightKg ?? 0), span = weightUnit == .imperial ? 80 : 36
        guard goal == .lose else { return current + 1...current + span }
        let highest = max(1, current - 1)
        return min(lowestHealthyWeight ?? max(1, current - span), highest)...highest
    }

    /// BMI 18.5, rounded up to a whole unit.
    private var lowestHealthyWeight: Int? {
        guard let heightCm else { return nil }
        let kg = 18.5 * heightCm * heightCm / 10000
        return Int((weightUnit == .imperial ? GoalsCalculator.kgToLbs(kg) : kg).rounded(.up))
    }

    public var targetWeight: Int {
        get { displayed(targetWeightKg ?? 0) }
        set { targetWeightKg = weightUnit == .imperial ? GoalsCalculator.lbsToKg(Double(newValue)) : Double(newValue) }
    }

    public var timelineMonths: Int {
        get {
            guard let timelineWeeks else { return Self.defaultMonths }
            let months = Int(NumberFormat.jsRound(timelineWeeks / Self.weeksPerMonth))
            return min(max(months, Self.timelineMonthRange.lowerBound), Self.timelineMonthRange.upperBound)
        }
        set { timelineWeeks = Double(newValue) * Self.weeksPerMonth }
    }

    public var hasValidWeightTarget: Bool {
        guard let targetWeightKg, targetWeightKg > 0, let timelineWeeks, timelineWeeks > 0, let weightKg else { return false }
        switch goal {
        case .lose: return targetWeightKg < weightKg
        case .gain: return targetWeightKg > weightKg
        default: return true
        }
    }

    /// Also replaces a target that no longer fits after the weight or the goal changed.
    public mutating func seedWeightTarget() {
        if timelineWeeks == nil { timelineMonths = Self.defaultMonths }
        let range = targetWeightRange
        guard targetWeightKg == nil || !range.contains(targetWeight) else { return }
        if goal == .lose, targetWeightKg != nil, targetWeight < range.lowerBound {
            targetWeight = range.lowerBound
            return
        }
        targetWeight = goal == .lose ? max(range.upperBound - 4, range.lowerBound) : range.lowerBound + 4
    }

    /// Calories would then be adjusted in the wrong direction, or not at all.
    public var hasReachedWeightTarget: Bool {
        guard let weightKg, let targetWeightKg else { return false }
        switch goal {
        case .lose: return weightKg <= targetWeightKg
        case .gain: return weightKg >= targetWeightKg
        default: return false
        }
    }

    public var weeklyRate: String? {
        guard let weightKg, let targetWeightKg, let timelineWeeks, timelineWeeks > 0 else { return nil }
        let kg = abs((targetWeightKg - weightKg) / timelineWeeks)
        return weightUnit == .imperial ? "\(NumberFormat.toFixed(GoalsCalculator.kgToLbs(kg), 1)) lbs/week" : "\(NumberFormat.toFixed(kg, 2)) kg/week"
    }

    public var paceWarning: String? {
        guard let input = goalsInput, let target = input.targetWeightKg, let weeks = input.timelineWeeks, weeks > 0 else { return nil }
        let bmr = GoalsCalculator.calculateBMR(sex: input.sex, weightKg: input.weightKg, heightCm: input.heightCm, age: input.age)
        let adjustment = GoalsCalculator.calculateGoalAdjustment(currentWeightKg: input.weightKg, targetWeightKg: target, timelineWeeks: weeks)
        return PaceAdvisor.assess(.init(goal: input.goalType, sex: input.sex, currentWeightKg: input.weightKg, targetWeightKg: target, timelineWeeks: weeks,
                                        tdee: GoalsCalculator.calculateTDEE(bmr: bmr, activityLevel: input.activityLevel),
                                        dailyKcalAdjustment: adjustment)).message
    }

    private func displayed(_ kg: Double) -> Int {
        Int(NumberFormat.jsRound(weightUnit == .imperial ? GoalsCalculator.kgToLbs(kg) : kg))
    }
}
