/// Typed text, kept apart from the answers so that 13 inches is not rewritten to 1 ft 1 in while typing.
public struct BodyDraft: Equatable, Sendable {
    public var cm = "", feet = "", inches = "", weight = ""

    public init(_ data: OnboardingData) {
        if let height = data.heightCm {
            let imperial = GoalsCalculator.cmToFeetInches(height)
            (cm, feet, inches) = (Self.text(height), String(imperial.feet), String(imperial.inches))
        }
        if let kg = data.weightKg { weight = Self.text(data.weightUnit == .imperial ? GoalsCalculator.kgToLbs(kg) : kg) }
    }

    public func heightCm(_ unit: UnitSystem) -> Double? {
        guard unit == .imperial else { return Self.number(cm) }
        let (feet, inches) = (Self.number(feet), Self.number(inches))
        guard feet != nil || inches != nil else { return nil }
        return GoalsCalculator.feetInchesToCm(feet: feet ?? 0, inches: inches ?? 0)
    }

    public func weightKg(_ unit: UnitSystem) -> Double? {
        Self.number(weight).map { unit == .imperial ? GoalsCalculator.lbsToKg($0) : $0 }
    }

    private static func number(_ text: String) -> Double? {
        let digits = text.filter { "0123456789.".contains($0) }
        // Longer numbers are typos, and huge ones cannot be converted to `Int`.
        return digits.count > 5 ? nil : Double(digits)
    }

    private static func text(_ value: Double) -> String { NumberFormat.jsString(NumberFormat.jsRound(value)) }
}
