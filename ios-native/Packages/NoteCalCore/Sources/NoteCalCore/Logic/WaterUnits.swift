import Foundation

public enum WaterUnits {
    public enum WaterUnit: String, Codable, Sendable, CaseIterable {
        case ml, L, oz

        public var mlPerUnit: Double {
            switch self {
            case .ml: 1
            case .L: 1000
            case .oz: 29.5735
            }
        }
    }

    public struct WaterPreset: Equatable, Sendable, Identifiable {
        public let id: String
        public let label: String
        public let amountMl: Double
        public let displayValue: Double
        public let displayUnit: WaterUnit
    }

    public static let presets: [WaterPreset] = [
        WaterPreset(id: "glass", label: "Glass", amountMl: 250, displayValue: 250, displayUnit: .ml),
        WaterPreset(id: "cup", label: "Cup", amountMl: 240, displayValue: 240, displayUnit: .ml),
        WaterPreset(id: "mug", label: "Mug", amountMl: 350, displayValue: 350, displayUnit: .ml),
        WaterPreset(id: "bottle", label: "Bottle", amountMl: 500, displayValue: 500, displayUnit: .ml),
        WaterPreset(id: "sports", label: "Sports", amountMl: 750, displayValue: 750, displayUnit: .ml),
        WaterPreset(id: "bigBottle", label: "Big Bottle", amountMl: 1000, displayValue: 1, displayUnit: .L),
    ]

    public static func normalizeWaterUnit(_ raw: String) -> WaterUnit? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ml": .ml
        case "l": .L
        case "oz": .oz
        default: nil
        }
    }

    public static func toMl(_ value: Double, _ unit: WaterUnit) -> Double {
        guard value.isFinite, value >= 0 else { return 0 }
        return NumberFormat.jsRound(value * unit.mlPerUnit)
    }

    public static func fromMl(_ amountMl: Double, _ unit: WaterUnit) -> Double {
        guard amountMl.isFinite, amountMl >= 0 else { return 0 }
        return amountMl / unit.mlPerUnit
    }

    public static func formatInUnit(_ amountMl: Double, _ unit: WaterUnit) -> String {
        let raw = fromMl(amountMl, unit)
        switch unit {
        case .ml: return NumberFormat.jsString(NumberFormat.jsRound(raw))
        case .oz: return NumberFormat.jsString(raw.rounded(.down))
        case .L: return NumberFormat.jsString(NumberFormat.jsRound(raw * 100) / 100)
        }
    }
}
