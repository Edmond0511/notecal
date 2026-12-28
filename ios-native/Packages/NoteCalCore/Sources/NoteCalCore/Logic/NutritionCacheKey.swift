import Foundation

public enum NutritionCacheKey {
    public static let keyPrefix = "nutrition-cache:"
    /// Raise this when the AI model or prompt changes enough that saved answers should be asked for again.
    public static let currentPrefix = keyPrefix + "v2:"
    public static let minConfidence = 0.6

    // swiftlint:disable force_try
    public static func normalize(_ text: String) -> String {
        text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacing(try! Regex(#"^[-•*]\s*"#), with: "", maxReplacements: 1)
            .replacing(try! Regex(#"\s+"#), with: " ")
            .replacing(try! Regex(#"\s*,\s*"#), with: ", ")
            .replacing(try! Regex(#"[.!?]+$"#), with: "")
    }
    // swiftlint:enable force_try

    public static func storageKey(userId: String?, foodText: String) -> String {
        "\(currentPrefix)\(userId ?? "anon"):\(normalize(foodText))"
    }

    /// FatSecret's terms allow keeping its data for 24 hours.
    public static func lifetime(_ data: NutritionResolveResponse) -> TimeInterval {
        let day: TimeInterval = 24 * 60 * 60
        return data.resolved.contains { [.fatSecret, .fs].contains($0.source) } ? day : 90 * day
    }

    public static func confidenceScore(_ data: NutritionResolveResponse) -> Double {
        let confidences = data.resolved.map(\.confidence)
        guard !confidences.isEmpty else { return 0 }
        let average = confidences.reduce(0, +) / Double(confidences.count)

        var multiplier = 1.0
        if data.totals.kcal > 2000 { multiplier *= 0.8 }
        if data.totals.protein > 0 && data.totals.fat > 0 && data.totals.carbs > 0 { multiplier *= 1.1 }
        if Set(confidences).count == 1 && average == 0.8 { multiplier *= 0.9 }

        return min(1.0, (average * multiplier * 100).rounded() / 100)
    }
}
