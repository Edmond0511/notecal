import Foundation

extension EntryBuilders {
    /// How much of a food to log: one of its servings, or a weight typed by the user.
    public struct Amount: Equatable, Sendable {
        public static let units: [QuantityUnits.QuantityUnit] = [.g, .oz, .lbs]

        public private(set) var text = ""
        public private(set) var unit = QuantityUnits.QuantityUnit.g
        public private(set) var servingId: String?
        /// False when the food only has servings of unknown weight.
        public let isScalable: Bool
        /// `text` shows this rounded.
        private var servingGrams: Double?

        /// `grams` is the amount to start with instead of the default serving.
        public init(servings: [FatSecretServing], grams: Double? = nil) {
            guard !servings.isEmpty else {
                isScalable = true
                select(grams: grams ?? 100)
                return
            }
            let serving = defaultServing(servings)
            isScalable = (serving.metricAmount ?? 0) > 0
            if isScalable, let grams, grams > 0, grams != serving.metricAmount {
                if let match = servings.first(where: { $0.metricAmount == grams }) { select(match) } else { select(grams: grams) }
            } else {
                select(serving)
            }
        }

        /// Recent foods open in the unit they were logged in.
        public init(_ result: DatabaseSearchResult) {
            self.init(servings: result.fsServings ?? [], grams: result.defaultServingG)
            guard isScalable, let label = result.defaultServingLabel, let unit = Self.units.first(where: { label.hasSuffix($0.rawValue) }), unit != .g
            else { return }
            convert(to: unit)
            // `convert` rounds too much for a small amount such as 0.125 lbs.
            if let grams = result.defaultServingG, servingId == nil, let converted = QuantityUnits.fromGrams(grams, unit) {
                text = NumberFormat.jsString(NumberFormat.jsRound(converted * 10000) / 10000)
            }
        }

        /// Nil while a serving is selected, and when the text is not a positive number.
        public var customGrams: Double? {
            guard servingId == nil, let value, let grams = QuantityUnits.toGrams(value, unit) else { return nil }
            return NumberFormat.jsRound(grams * 100) / 100
        }

        public mutating func select(_ serving: FatSecretServing) {
            (servingId, servingGrams, unit) = (serving.servingId, serving.metricAmount, .g)
            text = serving.metricAmount.map { NumberFormat.jsString(NumberFormat.jsRound($0)) } ?? ""
        }

        public mutating func select(grams: Double) {
            (servingId, servingGrams, unit, text) = (nil, nil, .g, NumberFormat.jsString(grams))
        }

        public mutating func type(_ newText: String) {
            guard newText != text else { return }
            (servingId, servingGrams, text) = (nil, nil, newText)
        }

        public mutating func step(up: Bool) {
            let (size, minimum, fallback) = switch unit {
            case .oz: (0.5, 0.1, 1.0)
            case .lbs: (0.1, 0.1, 1.0)
            default: (10.0, 1.0, 100.0)
            }
            type(Self.format(max(minimum, (value ?? fallback) + (up ? size : -size)), unit))
        }

        public mutating func convert(to newUnit: QuantityUnits.QuantityUnit) {
            guard newUnit != unit else { return }
            if let grams = servingGrams ?? customGrams, let converted = QuantityUnits.fromGrams(grams, newUnit) {
                text = Self.format(converted, newUnit)
            }
            unit = newUnit
        }

        private var value: Double? {
            Double(text.replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        }

        private static func format(_ value: Double, _ unit: QuantityUnits.QuantityUnit) -> String {
            unit == .g ? NumberFormat.jsString(NumberFormat.jsRound(value)) : QuantityUnits.formatQtyValue(value)
        }
    }
}
