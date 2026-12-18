public enum TrialLabel {
    public struct IntroOffer: Codable, Equatable, Sendable {
        public var price: Double
        public var priceString: String
        public var periodNumberOfUnits: Int
        public var periodUnit: String

        public init(price: Double, priceString: String, periodNumberOfUnits: Int, periodUnit: String) {
            self.price = price
            self.priceString = priceString
            self.periodNumberOfUnits = periodNumberOfUnits
            self.periodUnit = periodUnit
        }
    }

    public static func label(for intro: IntroOffer?) -> String? {
        guard let intro, intro.price == 0, intro.periodNumberOfUnits > 0 else { return nil }
        let count = intro.periodNumberOfUnits
        let noun = switch intro.periodUnit {
        case "WEEK", "week": "week"
        case "MONTH", "month": "month"
        default: "day"
        }
        return "\(count) \(noun)\(count == 1 ? "" : "s") free"
    }
}
