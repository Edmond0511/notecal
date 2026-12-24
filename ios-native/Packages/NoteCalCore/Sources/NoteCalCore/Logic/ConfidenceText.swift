/// Why a food has its confidence score.
public struct ConfidenceText: Equatable, Sendable {
    public let facts: String
    /// How the score was set and what would raise it.
    public let score: String

    public init(_ item: FoodItem) {
        let percent = Self.percent(item.confidence)
        let saved = [item.reasoning?.confidenceAnalysis, item.reasoning?.confidenceExplanation].compactMap(\.self).first { !$0.isEmpty }
        if let original = item.originalMacros, original != item.macros {
            (facts, score) = ("You changed these numbers by hand.", "The \(percent) is for the numbers before your change.")
        } else if item.source == .local, item.sourceId == "water" {
            (facts, score) = ("Plain water has no calories.", "Water always scores \(percent).")
        } else if let saved {
            let parts = saved.split(separator: "\n\n", maxSplits: 1)
            (facts, score) = (String(parts[0]), parts.count > 1 ? String(parts[1]) : "")
        } else if [.fs, .fdc, .off].contains(item.source) {
            facts = item.barcode == nil ? "You picked this food yourself, so the numbers are for that exact item." : "You scanned this product, so the numbers are for that exact item."
            score = "\(item.barcode == nil ? "Picked" : "Scanned") foods score \(percent)."
        } else {
            (facts, score) = ("The reasons for this score were not saved.", "")
        }
    }

    public static func percent(_ confidence: Double) -> String { "\(NumberFormat.jsString(NumberFormat.jsRound(confidence * 100)))%" }
}
