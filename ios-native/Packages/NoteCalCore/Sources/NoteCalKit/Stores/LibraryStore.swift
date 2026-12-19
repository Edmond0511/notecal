import Foundation
import NoteCalCore
import SwiftData

/// Saved entries and custom meals.
@MainActor public struct LibraryStore {
    private let services: UserServices
    private let entryStore: EntryStore
    private var context: ModelContext { services.container.mainContext }

    public init?(session: AppSession) {
        guard let services = session.services, let entryStore = EntryStore(session: session) else { return nil }
        (self.services, self.entryStore) = (services, entryStore)
    }

    public func savedEntry(matching rawText: String) throws -> SavedEntry? { try savedRecord(matching: rawText)?.value }

    /// Ignores entries that are not resolved. Saving the same text again counts as a use.
    public func saveEntry(_ entry: Entry) async throws {
        guard let saved = EntryBuilders.savedEntry(from: entry, id: RecordIDs.shared.next(), now: .now) else { return }
        let existing = try savedRecord(matching: entry.rawText)
        if let existing {
            (existing.lastUsedAt, existing.usageCount) = (.now, existing.usageCount + 1)
        } else {
            context.insert(SavedEntryRecord(saved))
        }
        let id = existing?.id ?? saved.id
        try context.save()
        try await services.pusher.markDirty(table: .savedEntries, id: id)
    }

    public func deleteSavedEntry(id: String) async throws {
        guard let record = try savedRecords([id]).first else { return }
        context.delete(record)
        try context.save()
        try await services.pusher.pushDelete(table: .savedEntries, id: id)
    }

    /// Adds them to the day in the order they were saved.
    public func useSavedEntries(ids: Set<String>, date: DayKey) async throws {
        let mode = try entryMode()
        for id in try savedRecords(Array(ids)).map(\.id) {
            guard let record = try savedRecords([id]).first else { continue }
            var entry = EntryBuilders.entry(fromSaved: record.value, entryId: RecordIDs.shared.next(), date: date, mode: mode, now: .now)
            // Text saved in freeform mode has no dash. Without one, the next reconcile in dash mode would delete the entry.
            if mode == .dash, EntryParsing.foodText(fromLine: entry.rawText, mode: mode) == nil {
                entry.rawText = "\(EntryParsing.emDash) \(entry.rawText)"
            }
            (record.lastUsedAt, record.usageCount) = (.now, record.usageCount + 1)
            try await entryStore.addResolved(entry)
            try await services.pusher.markDirty(table: .savedEntries, id: id)
        }
    }

    public func addMeal(name: String, items: [CustomMealItem]) async throws {
        let (id, now) = (RecordIDs.shared.next(), Date.now)
        context.insert(CustomMealRecord(CustomMeal(id: id, name: name, items: items, totalMacros: Self.totalMacros(of: items),
                                                   createdAt: now, updatedAt: now, lastUsedAt: now, usageCount: 0)))
        try context.save()
        try await services.pusher.markDirty(table: .customMeals, id: id)
    }

    public func updateMeal(id: String, name: String, items: [CustomMealItem]) async throws {
        guard let record = try meal(id) else { return }
        (record.name, record.items, record.totalMacros, record.updatedAt) = (name, items, Self.totalMacros(of: items), .now)
        try context.save()
        try await services.pusher.markDirty(table: .customMeals, id: id)
    }

    public func deleteMeal(id: String) async throws {
        guard let record = try meal(id) else { return }
        context.delete(record)
        try context.save()
        try await services.pusher.pushDelete(table: .customMeals, id: id)
    }

    public func useMeal(id: String, date: DayKey) async throws {
        guard let record = try meal(id) else { return }
        let entry = EntryBuilders.entry(fromMeal: record.value, entryId: RecordIDs.shared.next(), date: date, mode: try entryMode(), now: .now)
        (record.lastUsedAt, record.usageCount) = (.now, record.usageCount + 1)
        try await entryStore.addResolved(entry)
        try await services.pusher.markDirty(table: .customMeals, id: id)
    }

    /// Only the four main macros, as in RN.
    public nonisolated static func totalMacros(of items: [CustomMealItem]) -> Macros {
        items.map(\.macros).reduce(into: Macros(kcal: 0, protein: 0, fat: 0, carbs: 0)) { total, macros in
            total.kcal += macros.kcal
            total.protein += macros.protein
            total.fat += macros.fat
            total.carbs += macros.carbs
        }
    }

    private func entryMode() throws -> EntryMode { try AppSettings.load(from: services.defaults).entryMode }

    private func savedRecord(matching rawText: String) throws -> SavedEntryRecord? {
        func normalized(_ text: String) -> String { text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        let text = normalized(rawText)
        return try context.fetch(FetchDescriptor<SavedEntryRecord>(sortBy: [SortDescriptor(\.createdAt)])).first { normalized($0.rawText) == text }
    }

    private func savedRecords(_ ids: [String]) throws -> [SavedEntryRecord] {
        try context.fetch(FetchDescriptor<SavedEntryRecord>(predicate: #Predicate { ids.contains($0.id) }, sortBy: [SortDescriptor(\.createdAt)]))
    }

    private func meal(_ id: String) throws -> CustomMealRecord? {
        try context.fetch(FetchDescriptor<CustomMealRecord>(predicate: #Predicate { $0.id == id })).first
    }
}

extension SavedEntry {
    /// The text without its dash.
    public var label: String {
        guard rawText.hasPrefix("-") || rawText.hasPrefix(EntryParsing.emDash) else { return rawText }
        return String(rawText.dropFirst().drop(while: \.isWhitespace))
    }
}

extension CustomMealItem {
    /// Without `grams`, one serving. `servingId` picks one of the FatSecret servings.
    public init(search result: DatabaseSearchResult, servingId: String? = nil, grams: Double? = nil) {
        let servings = result.source == .fs ? result.fsServings ?? [] : []
        let serving = servings.first { $0.servingId == servingId } ?? servings.first { $0.metricUnit == "g" } ?? servings.first
        self.init(id: "meal-item-\(RecordIDs.shared.next())", label: result.name, brand: result.brand, source: result.source,
                  sourceId: result.foodId ?? result.fdcId.map(String.init) ?? result.offId ?? "", servingGrams: 100,
                  macros: Macros(kcal: 0, protein: 0, fat: 0, carbs: 0), macrosPer100g: result.macrosPer100g,
                  extendedNutrientsPer100g: result.extendedNutrientsPer100g, fsServings: result.fsServings)
        setAmount(grams: grams ?? serving.map(\.grams) ?? result.defaultServingG ?? 100, servingId: serving?.servingId)
    }

    public init(barcode product: BarcodeProduct, servingId: String? = nil, grams: Double? = nil) {
        self.init(search: DatabaseSearchResult(foodId: product.foodId, source: .fs, name: product.name, brand: product.brand,
                                               fsServings: product.servings), servingId: servingId, grams: grams)
    }

    /// Recalculates the nutrition, so macros edited by hand are lost.
    public mutating func setAmount(grams: Double, servingId: String?) {
        let serving = fsServings?.first { $0.servingId == servingId }
        let macros: Macros, nutrients: [String: Double], referenceGrams: Double
        if let serving {
            (macros, nutrients, referenceGrams) = (serving.macros, serving.extendedNutrients ?? [:], serving.grams)
        } else if let macrosPer100g {
            (macros, nutrients, referenceGrams) = (macrosPer100g, extendedNutrientsPer100g.map(Self.dictionary) ?? [:], 100)
        } else {
            (macros, nutrients, referenceGrams) = (self.macros, extendedNutrients.map(Self.dictionary) ?? [:], servingGrams)
        }
        let scale = referenceGrams > 0 ? grams / referenceGrams : 1
        self.macros = Self.scaled(macros, by: scale)
        extendedNutrients = Self.scaled(nutrients, by: scale)
        (servingGrams, fsSelectedServingId) = (grams, serving?.servingId)
        servingLabel = serving?.grams == grams ? serving?.description : nil
    }

    private static func scaled(_ macros: Macros, by scale: Double) -> Macros {
        let whole = { (value: Double) in NumberFormat.jsRound(value * scale) }
        let tenth = { (value: Double) in NumberFormat.jsRound(value * scale * 10) / 10 }
        return Macros(kcal: whole(macros.kcal), protein: tenth(macros.protein), fat: tenth(macros.fat), carbs: tenth(macros.carbs),
                      fiber: macros.fiber.map(tenth), sugar: macros.sugar.map(tenth), sodium: macros.sodium.map(whole),
                      potassium: macros.potassium.map(whole), water: macros.water.map(whole))
    }

    private static func scaled(_ nutrients: [String: Double], by scale: Double) -> ExtendedNutrients? {
        if nutrients.isEmpty { return nil }
        let value = { (name: String) in nutrients[name].map { NumberFormat.jsRound($0 * scale * 100) / 100 } }
        return ExtendedNutrients(
            saturatedFat: value("saturatedFat"), transFat: value("transFat"), cholesterol: value("cholesterol"), calcium: value("calcium"),
            iron: value("iron"), magnesium: value("magnesium"), phosphorus: value("phosphorus"), zinc: value("zinc"),
            vitaminA: value("vitaminA"), vitaminC: value("vitaminC"), vitaminD: value("vitaminD"), vitaminE: value("vitaminE"),
            vitaminK: value("vitaminK"), vitaminB6: value("vitaminB6"), vitaminB12: value("vitaminB12"), folate: value("folate"),
            niacin: value("niacin"), caffeine: value("caffeine"))
    }

    private static func dictionary(_ nutrients: ExtendedNutrients) -> [String: Double] {
        Mirror(reflecting: nutrients).children.reduce(into: [:]) { result, child in
            if let name = child.label, let value = child.value as? Double { result[name] = value }
        }
    }
}

extension FatSecretServing {
    /// As in RN, a serving of unknown weight counts as 100 g.
    public var grams: Double { metricAmount.flatMap { $0 > 0 ? $0 : nil } ?? 100 }
}

/// The nutrition facts label of a whole meal. Missing values count as zero, as in RN.
public struct MealFacts: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public enum Level: Sendable { case main, detail, vitamin }
        public let name: String
        public let amount: String
        public let level: Level
    }

    public let kcal: Double
    public let lines: [Line]

    public init(items: [CustomMealItem]) {
        func macro(_ key: KeyPath<Macros, Double>) -> Double { items.reduce(0) { $0 + $1.macros[keyPath: key] } }
        func optional(_ key: KeyPath<Macros, Double?>) -> Double { items.reduce(0) { $0 + ($1.macros[keyPath: key] ?? 0) } }
        func extended(_ key: KeyPath<ExtendedNutrients, Double?>) -> Double { items.reduce(0) { $0 + ($1.extendedNutrients?[keyPath: key] ?? 0) } }
        func grams(_ value: Double) -> String { NumberFormat.jsString(NumberFormat.jsRound(value * 10) / 10) + "g" }
        func whole(_ value: Double, _ unit: String) -> String { NumberFormat.jsString(NumberFormat.jsRound(value)) + unit }
        kcal = macro(\.kcal)
        lines = [
            Line(name: "Total Fat", amount: grams(macro(\.fat)), level: .main),
            Line(name: "Saturated Fat", amount: grams(extended(\.saturatedFat)), level: .detail),
            Line(name: "Trans Fat", amount: grams(extended(\.transFat)), level: .detail),
            Line(name: "Cholesterol", amount: whole(extended(\.cholesterol), "mg"), level: .main),
            Line(name: "Sodium", amount: whole(optional(\.sodium), "mg"), level: .main),
            Line(name: "Total Carbohydrate", amount: grams(macro(\.carbs)), level: .main),
            Line(name: "Dietary Fiber", amount: grams(optional(\.fiber)), level: .detail),
            Line(name: "Total Sugars", amount: grams(optional(\.sugar)), level: .detail),
            Line(name: "Protein", amount: grams(macro(\.protein)), level: .main),
            Line(name: "Vitamin A", amount: whole(extended(\.vitaminA), "mcg"), level: .vitamin),
            Line(name: "Vitamin C", amount: whole(extended(\.vitaminC), "mg"), level: .vitamin),
            Line(name: "Calcium", amount: whole(extended(\.calcium), "mg"), level: .vitamin),
            Line(name: "Iron", amount: whole(extended(\.iron), "mg"), level: .vitamin),
            Line(name: "Potassium", amount: whole(optional(\.potassium), "mg"), level: .vitamin),
        ]
    }
}
