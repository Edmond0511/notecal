import Foundation

/// Edits to one food item. `macros` always hold the values for all servings, so a new quantity rescales them.
public enum ItemMath {
    public enum Nutrient: String, CaseIterable, Sendable {
        case kcal, protein, fat, carbs, fiber, sugar, sodium, potassium, water

        public func value(in macros: Macros) -> Double? {
            switch self {
            case .kcal: macros.kcal
            case .protein: macros.protein
            case .fat: macros.fat
            case .carbs: macros.carbs
            case .fiber: macros.fiber
            case .sugar: macros.sugar
            case .sodium: macros.sodium
            case .potassium: macros.potassium
            case .water: macros.water
            }
        }

        func set(_ value: Double, in macros: inout Macros) {
            switch self {
            case .kcal: macros.kcal = value
            case .protein: macros.protein = value
            case .fat: macros.fat = value
            case .carbs: macros.carbs = value
            case .fiber: macros.fiber = value
            case .sugar: macros.sugar = value
            case .sodium: macros.sodium = value
            case .potassium: macros.potassium = value
            case .water: macros.water = value
            }
        }
    }

    public enum Quantity: Equatable, Sendable {
        case servings(Double)
        case weight(Double, QuantityUnits.QuantityUnit)
        case portions(Double, CommonPortion)
        case fatSecret(Double, servingID: String)

        var amount: Double {
            switch self {
            case .servings(let amount), .weight(let amount, _), .portions(let amount, _), .fatSecret(let amount, _): amount
            }
        }
    }

    /// The first edit keeps the calculated values for a revert.
    public static func setting(_ nutrient: Nutrient, to value: Double, in item: FoodItem) -> FoodItem {
        guard value.isFinite, value >= 0 else { return item }
        var item = item
        item.originalMacros = item.originalMacros ?? item.macros
        nutrient.set(value, in: &item.macros)
        return item
    }

    public static func reverting(_ nutrient: Nutrient, in item: FoodItem) -> FoodItem {
        guard let original = item.originalMacros, let value = nutrient.value(in: original) else { return item }
        var item = item
        nutrient.set(value, in: &item.macros)
        if item.macros == original { item.originalMacros = nil }
        return item
    }

    public static func revertingAll(_ item: FoodItem) -> FoodItem {
        guard let original = item.originalMacros else { return item }
        var item = item
        (item.macros, item.originalMacros) = (original, nil)
        return item
    }

    public static func setting(_ quantity: Quantity, in item: FoodItem) -> FoodItem {
        let servings = item.servings ?? 1
        guard quantity.amount.isFinite, quantity.amount > 0, servings > 0 else { return item }
        let grams = gramsPerServing(item)
        switch quantity {
        case .servings(let count):
            return scaled(item, by: count / servings, servings: count)
        case .portions(let count, let portion):
            let count = grams.map { count * portion.grams / $0 } ?? count
            return scaled(item, by: count / servings, servings: count)
        case .weight(let amount, let unit):
            guard let grams, let newGrams = QuantityUnits.toGrams(amount, unit) else { return item }
            var item = scaled(item, by: newGrams / (grams * servings), servings: 1)
            (item.qty, item.unit) = (amount, unit.rawValue)
            return item
        case .fatSecret(let count, let id):
            guard let serving = item.fsServings?.first(where: { $0.servingId == id }) else { return item }
            var item = item
            (item.macros, item.originalMacros, item.servings) = (serving.macros, serving.macros, 1)
            (item.qty, item.unit, item.fsSelectedServingId) = (serving.metricAmount ?? 0, serving.metricUnit ?? "serving", id)
            return count == 1 ? item : scaled(item, by: count, servings: count)
        }
    }

    /// Nil when the unit is not a weight, such as "cup".
    public static func gramsPerServing(_ item: FoodItem) -> Double? {
        guard let unit = QuantityUnits.normalizeUnit(item.unit), let grams = QuantityUnits.toGrams(item.qty, unit), grams > 0 else { return nil }
        return grams
    }

    /// "×1.5", or the weight of a single serving such as "182g".
    public static func quantityText(_ item: FoodItem) -> String {
        let servings = item.servings ?? 1
        if servings == 1, QuantityUnits.normalizeUnit(item.unit) != nil { return QuantityUnits.formatQtyValue(item.qty) + item.unit }
        return "×" + (servings == servings.rounded() ? NumberFormat.jsString(servings) : NumberFormat.toFixed(servings, 1))
    }

    /// Water only counts toward the daily water total.
    public static func isWater(_ item: FoodItem) -> Bool {
        let macros = item.macros
        return item.sourceId == "water"
            || (macros.water ?? 0) > 0 && macros.kcal == 0 && macros.protein == 0 && macros.fat == 0 && macros.carbs == 0
    }

    public static func total(_ nutrient: Nutrient, of items: [FoodItem]) -> Double {
        items.reduce(0) { $0 + (nutrient.value(in: $1.macros) ?? 0) }
    }

    private static func scaled(_ item: FoodItem, by scale: Double, servings: Double) -> FoodItem {
        let whole = { NumberFormat.jsRound($0 * scale) }
        let tenth = { NumberFormat.jsRound($0 * scale * 10) / 10 }
        var item = item
        let old = item.macros
        item.macros = Macros(kcal: whole(old.kcal), protein: tenth(old.protein), fat: tenth(old.fat), carbs: tenth(old.carbs),
                             fiber: old.fiber.map(tenth), sugar: old.sugar.map(tenth), sodium: old.sodium.map(whole),
                             potassium: old.potassium.map(whole), water: old.water.map(whole))
        (item.servings, item.originalMacros) = (servings, nil)
        return item
    }
}
