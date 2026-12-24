import Foundation
import NoteCalCore

/// What the Personal Info form shows. Heights and weights that were not typed keep their stored value, however they are displayed.
public struct PersonalInfoDraft: Equatable, Sendable {
    public static let maxNameLength = 40
    // Wide enough for any real person, so only typos fall outside.
    private static let heights = 50.0...275, weights = 10.0...650

    public var firstName, lastName, age: String
    public var sex: Sex
    public var heightUnit: UnitSystem { didSet { if heightUnit != oldValue { showHeight() } } }
    public var weightUnit: UnitSystem { didSet { if weightUnit != oldValue { showWeight() } } }
    public private(set) var heightCm: Double?
    public private(set) var weightKg: Double?
    private var cmText = "", feetText = "", inchesText = "", weightText = ""

    public init(goals: UserGoals, profile: UserProfile?, units: UnitSystem) {
        (firstName, lastName, age) = (profile?.firstName ?? "", profile?.lastName ?? "", NumberFormat.jsString(goals.age))
        (sex, heightUnit, weightUnit, heightCm, weightKg) = (goals.sex, units, units, goals.heightCm, goals.weightKg)
        showHeight()
        showWeight()
    }

    // SwiftUI also writes the unchanged text back when the focus moves, which must not round the stored value.
    public var cm: String {
        get { cmText }
        set { if newValue != cmText { (cmText, heightCm) = (newValue, Self.number(newValue)) } }
    }
    public var feet: String {
        get { feetText }
        set { if newValue != feetText { feetText = newValue; readFeetAndInches() } }
    }
    public var inches: String {
        get { inchesText }
        set { if newValue != inchesText { inchesText = newValue; readFeetAndInches() } }
    }
    public var weight: String {
        get { weightText }
        set {
            guard newValue != weightText else { return }
            weightText = newValue
            weightKg = Self.number(newValue).map { weightUnit == .imperial ? GoalsCalculator.lbsToKg($0) : $0 }
        }
    }

    public var ageYears: Int { Int(age) ?? 0 }

    public var validationError: String? {
        if !(13...100).contains(ageYears) { return "Age must be between 13 and 100" }
        if !Self.heights.contains(heightCm ?? 0) { return "Enter a valid height" }
        if !Self.weights.contains(weightKg ?? 0) { return "Enter a valid weight" }
        return nil
    }

    public func hasNameChanges(from profile: UserProfile?) -> Bool {
        firstName.trimmed != (profile?.firstName ?? "") || lastName.trimmed != (profile?.lastName ?? "")
    }

    public func hasMetricChanges(from goals: UserGoals) -> Bool {
        Double(ageYears) != goals.age || sex != goals.sex || abs((heightCm ?? 0) - goals.heightCm) > 0.1 || abs((weightKg ?? 0) - goals.weightKg) > 0.05
    }

    /// Nil while the height or weight is missing or only partly typed.
    public var bmi: Double? {
        guard let heightCm, let weightKg, Self.heights.contains(heightCm), Self.weights.contains(weightKg) else { return nil }
        return GoalsCalculator.calculateBMI(weightKg: weightKg, heightCm: heightCm)
    }

    private mutating func showHeight() {
        let (feet, inches) = GoalsCalculator.cmToFeetInches(heightCm ?? 0)
        cmText = heightCm.map { NumberFormat.jsString(NumberFormat.jsRound($0 * 10) / 10) } ?? ""
        (feetText, inchesText) = heightCm == nil ? ("", "") : (String(feet), String(inches))
    }

    private mutating func showWeight() { weightText = weightKg.map { WeightFormat.text($0, weightUnit) } ?? "" }

    private mutating func readFeetAndInches() {
        let (feet, inches) = (Self.number(feetText), Self.number(inchesText))
        heightCm = feet == nil && inches == nil ? nil : GoalsCalculator.feetInchesToCm(feet: feet ?? 0, inches: inches ?? 0)
    }

    private static func number(_ text: String) -> Double? {
        let text = WeightFormat.cleanInput(text)
        // Longer numbers are typos, and huge ones cannot be converted to `Int`.
        return text.count > 6 ? nil : Double(text)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
