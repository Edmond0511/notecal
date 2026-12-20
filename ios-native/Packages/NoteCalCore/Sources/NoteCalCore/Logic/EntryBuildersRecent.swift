import Foundation

extension EntryBuilders {
    /// The last five foods added from search, for the idle search screen. `entries` must be sorted newest first.
    public static func recentSearches(in entries: some Sequence<Entry>, clearedAt: Date?) -> [DatabaseSearchResult] {
        var labels = Set<String>(), results = [DatabaseSearchResult]()
        for entry in entries where entry.status == .ok {
            if let clearedAt, entry.updatedAt <= clearedAt { break }
            for item in entry.items where item.id.contains("dbsearch") && labels.insert(item.label.lowercased()).inserted {
                results.append(searchResult(from: item))
                if results.count == 5 { return results }
            }
        }
        return results
    }

    private static func searchResult(from item: FoodItem) -> DatabaseSearchResult {
        let fdcId = item.source == .fdc ? Int(item.sourceId) : nil
        let isFatSecret = item.source == .fs
        let amount = item.qty * (item.servings ?? 1)
        // A unit that is not a weight, such as "ml", counts as grams, as it does in `FatSecretServing.metricAmount`.
        let grams = QuantityUnits.normalizeUnit(item.unit).flatMap { QuantityUnits.toGrams(amount, $0) } ?? amount
        let nutrients = item.extendedNutrientsPer100g.map { ExtendedNutrients(dictionary: $0) }
        return DatabaseSearchResult(
            foodId: isFatSecret ? item.sourceId : nil, fdcId: fdcId,
            offId: isFatSecret || fdcId != nil ? nil : "local-\(item.label.lowercased())",
            source: isFatSecret ? .fs : fdcId != nil ? .fdc : .off, name: item.label, brand: item.brand,
            macrosPer100g: grams > 0 ? scaled(item.macros) { $0 / grams * 100 } : item.macros,
            extendedNutrientsPer100g: nutrients, defaultServingG: grams > 0 ? grams : nil,
            defaultServingLabel: grams > 0 ? NumberFormat.jsString(amount) + item.unit : nil, portions: item.commonPortions, fsServings: item.fsServings)
    }
}

private extension ExtendedNutrients {
    init(dictionary: [String: Double]) {
        self.init(
            saturatedFat: dictionary["saturatedFat"], transFat: dictionary["transFat"], cholesterol: dictionary["cholesterol"],
            calcium: dictionary["calcium"], iron: dictionary["iron"], magnesium: dictionary["magnesium"], phosphorus: dictionary["phosphorus"],
            zinc: dictionary["zinc"], vitaminA: dictionary["vitaminA"], vitaminC: dictionary["vitaminC"], vitaminD: dictionary["vitaminD"],
            vitaminE: dictionary["vitaminE"], vitaminK: dictionary["vitaminK"], vitaminB6: dictionary["vitaminB6"],
            vitaminB12: dictionary["vitaminB12"], folate: dictionary["folate"], niacin: dictionary["niacin"], caffeine: dictionary["caffeine"])
    }
}
