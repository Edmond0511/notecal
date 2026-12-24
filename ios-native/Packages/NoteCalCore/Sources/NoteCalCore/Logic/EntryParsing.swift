import Foundation

public enum EntryParsing {
    /// Trimmed document lines that count as entries.
    public static func entryLines(in document: String) -> [String] { document.components(separatedBy: "\n").compactMap(foodText) }

    /// The food text an entry line resolves, or nil when the line is blank.
    public static func foodText(fromLine line: String) -> String? {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Older notes and saved entries may start with a list dash.
    public static func withoutDash(_ text: String) -> String {
        guard text.hasPrefix("-") || text.hasPrefix("\u{2014}") else { return text }
        let food = String(text.dropFirst().drop(while: \.isWhitespace))
        return food.isEmpty ? text : food
    }

    public static func waterAmountMl(_ text: String) -> Double? {
        let kind = #"((?:sparkling|mineral|soda|fizzy|still)\s+)?(?:water|agua|h2o)"#
        let amount = #"(\d+(?:\.\d+)?)"#
        // swiftlint:disable force_try
        let waterFirst = try! Regex(#"\#(kind)\s*,?\s*\#(amount)\s*(ml|l|oz)?"#).ignoresCase().asciiOnlyDigits()
        let qtyFirst = try! Regex(#"\#(amount)\s*(ml|l|oz)?\s*(?:of\s+)?\#(kind)"#).ignoresCase().asciiOnlyDigits()
        // swiftlint:enable force_try

        if let match = try? waterFirst.wholeMatch(in: text) {
            return toMl(match.output[2].substring, unit: match.output[3].substring)
        }
        if let match = try? qtyFirst.wholeMatch(in: text) {
            return toMl(match.output[1].substring, unit: match.output[2].substring)
        }
        return nil
    }

    public static func waterItem(entryId: String, amountMl: Double) -> FoodItem {
        FoodItem(id: "\(entryId)-water", entryId: entryId, label: "Water", qty: amountMl, unit: "mL",
                 source: .local, sourceId: "water",
                 macros: Macros(kcal: 0, protein: 0, fat: 0, carbs: 0, water: amountMl), confidence: 1.0)
    }

    public static func assignItemIds(_ items: [FoodItem], entryId: String, now: Date) -> [FoodItem] {
        let ms = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        return items.enumerated().map { index, item in
            var item = item
            if item.id.isEmpty { item.id = "\(entryId)-item-\(index)-\(ms)" }
            item.entryId = entryId
            if item.source == .usda { item.source = .fdc } else if item.source.rawValue.isEmpty { item.source = .ai }
            return item
        }
    }

    private static func toMl(_ amount: Substring?, unit: Substring?) -> Double? {
        guard let amount, let value = Double(amount) else { return nil }
        let factor: Double = switch unit?.lowercased() {
        case "l": 1000
        case "oz": 29.5735
        default: 1
        }
        return (value * factor).rounded()
    }
}
