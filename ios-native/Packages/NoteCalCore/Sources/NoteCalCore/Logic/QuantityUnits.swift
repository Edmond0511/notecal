import Foundation

public enum QuantityUnits {
    public enum QuantityUnit: String, Codable, Sendable, CaseIterable {
        case servings, g, oz, lbs, portion
    }

    public static let weightUnits: [QuantityUnit] = [.servings, .g, .oz, .lbs]

    public static let gramsPer: [QuantityUnit: Double] = [.g: 1, .oz: 28.3495, .lbs: 453.592]

    public static func normalizeUnit(_ unit: String) -> QuantityUnit? {
        switch unit.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "g", "gram", "grams": .g
        case "oz", "ounce", "ounces": .oz
        case "lb", "lbs", "pound", "pounds": .lbs
        default: nil
        }
    }

    public static func toGrams(_ value: Double, _ unit: QuantityUnit) -> Double? {
        unit == .servings ? nil : value * (gramsPer[unit] ?? 1)
    }

    public static func fromGrams(_ grams: Double, _ unit: QuantityUnit) -> Double? {
        unit == .servings ? nil : grams / (gramsPer[unit] ?? 1)
    }

    public static func formatQtyValue(_ val: Double) -> String {
        if val == val.rounded() { return NumberFormat.jsString(val) }
        if val >= 100 { return NumberFormat.toFixed(val, 0) }
        if val >= 10 { return NumberFormat.toFixed(val, 1) }
        return NumberFormat.toFixed(val, 2)
    }
}
