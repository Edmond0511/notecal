import Foundation

public enum EntryBuilders {
    /// `grams` is a custom amount typed by the user; leave it nil when a serving is selected as is.
    /// `product.servings` must not be empty, which `BarcodeAPI.lookup` guarantees.
    public static func entry(fromBarcode product: BarcodeProduct, servingId: String? = nil, grams: Double? = nil,
                             macroOverrides: MacroOverrides? = nil, entryId: String, date: DayKey, mode: EntryMode, now: Date) -> Entry {
        let serving = servingId.map { id in product.servings.first { $0.servingId == id } ?? product.servings[0] }
            ?? defaultServing(product.servings)
        let brand = product.brand.map { " (\($0))" } ?? ""
        var item = fatSecretItem(id: "\(entryId)-barcode-0", entryId: entryId, name: product.name, brand: product.brand,
                                 foodId: product.foodId, servings: product.servings, serving: serving, grams: grams,
                                 intro: "Scanned barcode \(product.barcode)\(brand)\n")
        item.barcode = product.barcode
        return entry(named: product.name, item: item, macroOverrides: macroOverrides, entryId: entryId, date: date, mode: mode, now: now)
    }

    /// `servingGrams` is a custom amount, as `grams` is for a barcode. Results without servings fall back to their default weight.
    public static func entry(fromSearch result: DatabaseSearchResult, servingId: String? = nil, servingGrams: Double? = nil,
                             macroOverrides: MacroOverrides? = nil, entryId: String, date: DayKey, mode: EntryMode, now: Date) -> Entry {
        let id = "\(entryId)-dbsearch-0"
        let item = if result.source == .fs, let servings = result.fsServings, !servings.isEmpty {
            fatSecretItem(id: id, entryId: entryId, name: result.name, brand: result.brand, foodId: result.foodId ?? "",
                          servings: servings, serving: servings.first { $0.servingId == servingId } ?? defaultServing(servings),
                          grams: servingGrams)
        } else {
            per100gItem(id: id, entryId: entryId, result: result, grams: servingGrams ?? result.defaultServingG ?? 100)
        }
        return entry(named: result.name, item: item, macroOverrides: macroOverrides, entryId: entryId, date: date, mode: mode, now: now)
    }

    public static func entry(fromSaved saved: SavedEntry, entryId: String, date: DayKey, mode: EntryMode, now: Date) -> Entry {
        var rawText = saved.rawText
        if mode == .freeform, rawText.hasPrefix("-") || rawText.hasPrefix(EntryParsing.emDash) {
            rawText = String(rawText.dropFirst().drop(while: \.isWhitespace))
        }
        let items = saved.items.map { item in
            var item = item
            item.id = "\(entryId)-\(item.id)"
            item.entryId = entryId
            return item
        }
        return okEntry(id: entryId, date: date, rawText: rawText, kcal: saved.totalKcal, items: items, now: now)
    }

    public static func entry(fromMeal meal: CustomMeal, entryId: String, date: DayKey, mode: EntryMode, now: Date) -> Entry {
        let items = meal.items.enumerated().map { index, item in
            let provider = Provider(source: item.source, sourceId: item.sourceId, name: item.label)
            let servings = item.source == .fs ? item.fsServings ?? [] : []
            let serving = servings.first { $0.servingId == item.fsSelectedServingId } ?? servings.first
            let amount = serving.map { "Serving: \($0.description)" }
                ?? "Serving size: \(NumberFormat.jsString(NumberFormat.jsRound(item.servingGrams)))g"
            return FoodItem(
                id: "\(entryId)-meal-\(index)", entryId: entryId, label: item.label, brand: item.brand, qty: item.servingGrams, unit: "g",
                source: item.source, sourceId: item.sourceId, macros: item.macros, confidence: 0.95, citations: [provider.citation],
                reasoning: NutritionReasoning(interpretation: "\(item.label)\n• Nutrition data from \(provider.database)\n• \(amount)",
                                              assumptions: [], dataSource: provider.dataSource),
                fsServings: item.fsServings, fsSelectedServingId: item.fsSelectedServingId)
        }
        return okEntry(id: entryId, date: date, rawText: line(meal.name, mode: mode), kcal: meal.totalMacros.kcal, items: items, now: now)
    }

    public static func entry(fromPhoto items: [FoodItem], totals: Macros, entryId: String, date: DayKey, mode: EntryMode, now: Date) -> Entry {
        let photoItems = items.enumerated().map { index, item in
            var item = item
            item.id = "\(entryId)-photo-\(index)"
            return item
        }
        return okEntry(id: entryId, date: date, rawText: line(items.map(\.label).joined(separator: ", "), mode: mode), kcal: totals.kcal,
                       items: EntryParsing.assignItemIds(photoItems, entryId: entryId, now: now), now: now)
    }

    /// Nil when the entry is not resolved. Callers handle an already saved text themselves.
    public static func savedEntry(from entry: Entry, id: String, now: Date) -> SavedEntry? {
        guard entry.status == .ok, !entry.items.isEmpty else { return nil }
        let items = entry.items.map { item in
            var item = item
            item.entryId = ""
            return item
        }
        return SavedEntry(id: id, rawText: entry.rawText, items: items, totalKcal: entry.inlineKcal ?? 0,
                          createdAt: now, lastUsedAt: now, usageCount: 1)
    }

    private static func entry(named name: String, item: FoodItem, macroOverrides: MacroOverrides?, entryId: String,
                              date: DayKey, mode: EntryMode, now: Date) -> Entry {
        var item = item
        if let macroOverrides {
            item.originalMacros = item.originalMacros ?? item.macros
            item.macros = macroOverrides.applied(to: item.macros)
        }
        return okEntry(id: entryId, date: date, rawText: line(name, mode: mode), kcal: item.macros.kcal, items: [item], now: now)
    }

    private static func okEntry(id: String, date: DayKey, rawText: String, kcal: Double, items: [FoodItem], now: Date) -> Entry {
        Entry(id: id, date: date, rawText: rawText, inlineKcal: kcal, status: .ok, items: items, createdAt: now, updatedAt: now)
    }

    private static func line(_ text: String, mode: EntryMode) -> String {
        mode == .freeform ? text : "\(EntryParsing.emDash) \(text)"
    }
}
