public enum BmiScale {
    public enum Category: String, CaseIterable, Sendable {
        case underweight = "Underweight", normal = "Normal", overweight = "Overweight", obese = "Obese"

        public init(bmi: Double) { self = Self(rawValue: GoalsCalculator.getBMICategory(bmi).label)! }

        /// The part of the drawn scale this category covers.
        public var range: ClosedRange<Double> {
            switch self {
            case .underweight: 15...18.5
            case .normal: 18.5...25
            case .overweight: 25...30
            case .obese: 30...40
            }
        }
    }

    /// Younger people are classified by percentiles for their age and sex instead.
    public static let adultAge = 20

    /// 0 to 1 along the drawn scale.
    public static func position(_ bmi: Double) -> Double { min(max((bmi - 15) / 25, 0), 1) }

    /// Whole kg or lbs, rounded inward so that both ends count as normal.
    public static func healthyWeight(heightCm: Double, units: UnitSystem) -> ClosedRange<Int> {
        let squared = heightCm * heightCm / 10000
        let (low, high) = (18.5 * squared, 24.9 * squared)
        return units == .imperial
            ? Int(GoalsCalculator.kgToLbs(low).rounded(.up))...Int(GoalsCalculator.kgToLbs(high).rounded(.down))
            : Int(low.rounded(.up))...Int(high.rounded(.down))
    }
}
