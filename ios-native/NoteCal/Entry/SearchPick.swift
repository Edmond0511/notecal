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
        (food, amount) = (.found(result), .init(result))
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
    var macros: Macros { entry(id: "", date: "", now: .distantPast).items[0].macros }

    /// The food without macros edited by hand.
    var calculatedItem: FoodItem {
        var pick = self
        pick.overrides = .init()
        return pick.entry(id: "", date: "", now: .distantPast).items[0]
    }

    /// False when the size of a serving is unknown, or not in g or ml, which `EntryBuilders` cannot scale.
    var canEditQuantity: Bool { amount.isScalable && ["g", "ml"].contains(calculatedItem.unit) }

    /// "1 tbsp · 14g", or the weight alone when no serving matches it.
    var amountText: String {
        let item = calculatedItem, size = QuantityUnits.formatQtyValue(item.qty) + item.unit
        guard let serving = servings.first(where: { $0.servingId == amount.servingId }) else { return size }
        let isSize = serving.description.filter { $0 != " " } == size
        return isSize || !canEditQuantity ? serving.description : "\(serving.description) · \(size)"
    }

    /// Drops macros edited by hand, as they were for the old amount.
    mutating func setQuantity(_ quantity: ItemMath.Quantity) {
        let edited = ItemMath.setting(quantity, in: calculatedItem)
        let size = (ItemMath.gramsPerServing(edited) ?? edited.qty) * (edited.servings ?? 1)
        overrides = .init()
        if let serving = servings.first(where: { $0.metricAmount == size }) { amount.select(serving) } else {
            amount.select(grams: NumberFormat.jsRound(size * 100) / 100)
        }
    }

    mutating func setOverride(_ value: Double?, for nutrient: ItemMath.Nutrient) {
        switch nutrient {
        case .kcal: overrides.kcal = value
        case .protein: overrides.protein = value
        case .fat: overrides.fat = value
        case .carbs: overrides.carbs = value
        default: break
        }
    }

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

    func entry(id: String, date: DayKey, now: Date) -> Entry {
        let overrides = overrides == .init() ? nil : overrides
        return switch food {
        case .scanned(let product):
            EntryBuilders.entry(fromBarcode: product, servingId: amount.servingId, grams: amount.customGrams, macroOverrides: overrides,
                                entryId: id, date: date, now: now)
        case .found(let result):
            EntryBuilders.entry(fromSearch: result, servingId: amount.servingId, servingGrams: amount.customGrams, macroOverrides: overrides,
                                entryId: id, date: date, now: now)
        }
    }
}

extension AppSession {
    func log(_ picks: [SearchPick], on date: DayKey) async throws {
        guard let store = EntryStore(session: self) else { return }
        for pick in picks {
            try await store.addResolved(pick.entry(id: RecordIDs.shared.next(), date: date, now: .now))
        }
    }
}
