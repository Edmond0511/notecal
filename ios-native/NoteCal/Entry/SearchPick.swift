import NoteCalKit
import SwiftUI

/// A scanned or found food with the amount and macros the user chose.
struct SearchPick: Identifiable, Hashable {
    enum Food: Equatable { case scanned(BarcodeProduct), found(DatabaseSearchResult) }

    let id = UUID()
    private(set) var food: Food
    var amount: EntryBuilders.Amount
    var overrides = EntryBuilders.MacroOverrides()

    init(_ product: BarcodeProduct) { (food, amount) = (.scanned(product), .init(servings: product.servings)) }

    init(_ result: DatabaseSearchResult) {
        (food, amount) = (.found(result), .init(servings: result.fsServings ?? [], grams: result.defaultServingG))
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.food == b.food && a.amount == b.amount && a.overrides == b.overrides }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var name: String { switch food { case .scanned(let product): product.name; case .found(let result): result.name } }
    var brand: String? {
        let brand = switch food { case .scanned(let product): product.brand; case .found(let result): result.brand }
        return brand?.capitalized
    }
    var servings: [FatSecretServing] { switch food { case .scanned(let product): product.servings; case .found(let result): result.fsServings ?? [] } }
    var portions: [CommonPortion] { if case .found(let result) = food { result.portions ?? [] } else { [] } }
    /// From the same builder that logs the food, so the preview always matches the entry.
    var macros: Macros { entry(id: "", date: "", mode: .freeform, now: .distantPast).items[0].macros }

    @MainActor var mealItem: CustomMealItem {
        var item = switch food {
        case .scanned(let product): CustomMealItem(barcode: product, servingId: amount.servingId, grams: amount.customGrams)
        case .found(let result): CustomMealItem(search: result, servingId: amount.servingId, grams: amount.customGrams)
        }
        if overrides != .init() { item.macros = macros }
        return item
    }

    func isSameFood(as other: DatabaseSearchResult) -> Bool {
        guard case .found(let result) = food else { return false }
        return (result.source, result.foodId, result.fdcId, result.offId) == (other.source, other.foodId, other.fdcId, other.offId)
    }

    func entry(id: String, date: DayKey, mode: EntryMode, now: Date) -> Entry {
        let overrides = overrides == .init() ? nil : overrides
        return switch food {
        case .scanned(let product):
            EntryBuilders.entry(fromBarcode: product, servingId: amount.servingId, grams: amount.customGrams, macroOverrides: overrides,
                                entryId: id, date: date, mode: mode, now: now)
        case .found(let result):
            EntryBuilders.entry(fromSearch: result, servingId: amount.servingId, servingGrams: amount.customGrams, macroOverrides: overrides,
                                entryId: id, date: date, mode: mode, now: now)
        }
    }
}

extension AppSession {
    func log(_ picks: [SearchPick], on date: DayKey) async throws {
        guard let store = EntryStore(session: self), let settings = try SettingsStore(session: self)?.current() else { return }
        for pick in picks {
            try await store.addResolved(pick.entry(id: RecordIDs.shared.next(), date: date, mode: settings.entryMode, now: .now))
        }
    }
}
