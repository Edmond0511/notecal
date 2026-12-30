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

    /// What a person can change by hand.
    public enum Edit: Equatable, Sendable {
        case nutrient(Nutrient, Double)
        case quantity(Quantity)
        case revert(Nutrient), revertAll

        /// Whether the calories of the whole entry have to be added up again.
        var changesKcal: Bool {
            switch self {
            case .nutrient(let nutrient, _), .revert(let nutrient): nutrient == .kcal
            case .quantity, .revertAll: true
            }
        }

        func applied(to item: FoodItem) -> FoodItem {
            switch self {
            case .nutrient(let nutrient, let value): ItemMath.setting(nutrient, to: value, in: item)
            case .quantity(let quantity): ItemMath.setting(quantity, in: item)
            case .revert(let nutrient): ItemMath.reverting(nutrient, in: item)
            case .revertAll: ItemMath.revertingAll(item)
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
        // Scaling by 1 would still round the macros and drop the values to revert to.
        case .servings(servings): return item
        case .weight(let amount, let unit) where unit == QuantityUnits.normalizeUnit(item.unit) && amount == currentAmount(of: item, in: unit):
            return item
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
            guard let serving = item.fsServings?.first(where: { $0.servingId == id }), let amount = serving.metricAmount, amount > 0 else { return item }
            // A drink can be measured in ml, which is not a weight but still compares with ml.
            if item.qty > 0, item.unit == serving.metricUnit { return setting(.servings(count * amount / item.qty), in: item) }
            let servingGrams = QuantityUnits.toGrams(amount, QuantityUnits.normalizeUnit(serving.metricUnit ?? "g") ?? .g) ?? amount
            return setting(.servings(grams.map { count * servingGrams / $0 } ?? count), in: item)
        }
    }

    /// Nil when the unit is not a weight, such as "cup".
    public static func gramsPerServing(_ item: FoodItem) -> Double? {
        guard let unit = QuantityUnits.normalizeUnit(item.unit), let grams = QuantityUnits.toGrams(item.qty, unit), grams > 0 else { return nil }
        return grams
    }

    /// The amount of all servings, rounded for an edit field. Nil when it is not known in this unit.
    public static func amountText(of item: FoodItem, in unit: QuantityUnits.QuantityUnit) -> String? {
        currentAmount(of: item, in: unit).map(QuantityUnits.formatQtyValue)
    }

    /// Text that still matches `amountText` stands for the exact amount. Nil unless the amount is positive.
    public static func quantity(from text: String, in unit: QuantityUnits.QuantityUnit, of item: FoodItem) -> Quantity? {
        let exact = text == amountText(of: item, in: unit) ? currentAmount(of: item, in: unit) : nil
        guard let amount = exact ?? Double(text), amount > 0 else { return nil }
        return unit == .servings ? .servings(amount) : .weight(amount, unit)
    }

    private static func currentAmount(of item: FoodItem, in unit: QuantityUnits.QuantityUnit) -> Double? {
        let servings = item.servings ?? 1
        if unit == .servings { return servings }
        if unit == QuantityUnits.normalizeUnit(item.unit) { return item.qty * servings }
        return gramsPerServing(item).flatMap { QuantityUnits.fromGrams($0 * servings, unit) }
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

extension Entry {
    /// False when nothing changed.
    @discardableResult public mutating func apply(_ edit: ItemMath.Edit, toItem id: String) -> Bool {
        changeItem(id, changesKcal: edit.changesKcal, edit.applied)
    }

    /// `inlineKcal` can differ from the sum of the items, so an edit that leaves the calories alone keeps it. False when nothing changed.
    @discardableResult public mutating func changeItem(_ id: String, changesKcal: Bool = true, _ change: (FoodItem) -> FoodItem) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        let item = change(items[index])
        guard item != items[index] else { return false }
        items[index] = item
        if changesKcal { inlineKcal = ItemMath.total(.kcal, of: items) }
        return true
    }
}

extension CustomMealItem {
    /// This ingredient as a food to edit. When its macros are not the ones its food data gives, such as after an edit by hand,
    /// the food data is scaled to match, so a new amount keeps the edit.
    public var editable: (food: DatabaseSearchResult, amount: EntryBuilders.Amount) {
        let grams = servingGrams > 0 ? servingGrams : 100
        var food = DatabaseSearchResult(
            foodId: source == .fs ? sourceId : nil, fdcId: source == .fdc ? Int(sourceId) : nil, offId: source == .off ? sourceId : nil,
            source: source, name: label, brand: brand, macrosPer100g: macrosPer100g, extendedNutrientsPer100g: extendedNutrientsPer100g,
            defaultServingG: grams, fsServings: fsServings)
        var amount = EntryBuilders.Amount(servings: fsServings ?? [], grams: grams)
        if let serving = fsServings?.first(where: { $0.servingId == fsSelectedServingId }), serving.metricAmount == grams { amount.select(serving) }

        let calculated = EntryBuilders.entry(fromSearch: food, servingId: amount.servingId, servingGrams: amount.customGrams, entryId: "",
                                             date: "", now: .distantPast).items[0].macros
        let rounded = { (macros: Macros) in EntryBuilders.scaled(macros) { $0 } }
        if rounded(calculated) != rounded(macros) {
            food.macrosPer100g = unrounded(by: 100 / grams)
            food.fsServings = fsServings?.map { serving in
                var serving = serving
                serving.macros = unrounded(by: serving.metricAmount.map { $0 > 0 ? $0 / grams : 1 } ?? 1)
                return serving
            }
        }
        return (food, amount)
    }

    private func unrounded(by scale: Double) -> Macros {
        ItemMath.Nutrient.allCases.reduce(into: macros) { result, nutrient in
            if let value = nutrient.value(in: macros) { nutrient.set(value * scale, in: &result) }
        }
    }
}

/// The rows of a nutrition label for several foods together.
public struct NutritionFacts: Equatable, Sendable {
    public enum Level: Sendable { case main, detail, plain }

    public struct Row: Equatable, Sendable {
        public let label: String
        public let value: String
        public let level: Level
    }

    public let calories: String
    public let main: [Row]
    public let vitamins: [Row]

    public init(items: [CustomMealItem]) {
        func sum(_ value: (CustomMealItem) -> Double?) -> Double { items.reduce(0) { $0 + (value($1) ?? 0) } }
        func grams(_ value: Double) -> String { NumberFormat.jsString(NumberFormat.jsRound(value * 10) / 10) + "g" }
        func whole(_ value: Double) -> String { NumberFormat.jsString(NumberFormat.jsRound(value)) }
        func mg(_ value: Double) -> String { whole(value) + "mg" }

        calories = whole(sum { $0.macros.kcal })
        main = [
            Row(label: "Total Fat", value: grams(sum { $0.macros.fat }), level: .main),
            Row(label: "Saturated Fat", value: grams(sum { $0.extendedNutrients?.saturatedFat }), level: .detail),
            Row(label: "Trans Fat", value: grams(sum { $0.extendedNutrients?.transFat }), level: .detail),
            Row(label: "Cholesterol", value: mg(sum { $0.extendedNutrients?.cholesterol }), level: .main),
            Row(label: "Sodium", value: mg(sum { $0.macros.sodium }), level: .main),
            Row(label: "Total Carbohydrate", value: grams(sum { $0.macros.carbs }), level: .main),
            Row(label: "Dietary Fiber", value: grams(sum { $0.macros.fiber }), level: .detail),
            Row(label: "Total Sugars", value: grams(sum { $0.macros.sugar }), level: .detail),
            Row(label: "Protein", value: grams(sum { $0.macros.protein }), level: .main),
        ]
        vitamins = [
            Row(label: "Vitamin A", value: whole(sum { $0.extendedNutrients?.vitaminA }) + "mcg", level: .plain),
            Row(label: "Vitamin C", value: mg(sum { $0.extendedNutrients?.vitaminC }), level: .plain),
            Row(label: "Calcium", value: mg(sum { $0.extendedNutrients?.calcium }), level: .plain),
            Row(label: "Iron", value: mg(sum { $0.extendedNutrients?.iron }), level: .plain),
            Row(label: "Potassium", value: mg(sum { $0.macros.potassium }), level: .plain),
        ]
    }
}

/// Reasoning text with Markdown or HTML links, as the AI writes it.
public enum SourceText {
    public struct Part: Equatable, Sendable {
        public let text: String
        public let isLink: Bool
        /// Nil for a link that is not safe to open.
        public let url: URL?
    }

    public static func parts(of text: String) -> [Part] {
        // A Markdown address may contain one level of parentheses.
        let link = /\[([^\]]+)\]\(((?:[^()]|\([^)]*\))*)\)|<a\s+href=["']([^"']+)["'][^>]*>([^<]+)<\/a>/.ignoresCase()
        var parts: [Part] = [], end = text.startIndex
        func addText(upTo index: String.Index) {
            if end < index { parts.append(Part(text: String(text[end..<index]), isLink: false, url: nil)) }
        }
        for match in text.matches(of: link) {
            addText(upTo: match.range.lowerBound)
            let url = (match.2 ?? match.3).flatMap { URL(string: String($0)) }
            parts.append(Part(text: String(match.1 ?? match.4 ?? ""), isLink: true, url: url?.scheme?.lowercased() == "https" ? url : nil))
            end = match.range.upperBound
        }
        addText(upTo: text.endIndex)
        return parts
    }

    /// Such as "AI estimate based on typical beef stew values".
    public static func isAIEstimate(_ text: String) -> Bool {
        text.contains(/\bAI\b[^.]{0,20}\bestimat/.ignoresCase())
    }

    public static func label(for url: URL) -> String {
        let host = (url.host() ?? "").lowercased()
        let names = [
            ("fdc.nal.usda.gov", "USDA FDC"), ("usda.gov", "USDA"), ("mcdonalds.com", "McDonald's"), ("starbucks.com", "Starbucks"),
            ("openfoodfacts.org", "Open Food Facts"), ("fatsecret.com", "FatSecret"), ("food-guide.canada.ca", "CNF"),
            ("gov.uk", "UK Food Data"),
        ]
        if let name = names.first(where: { host == $0.0 || host.hasSuffix("." + $0.0) })?.1 { return name }
        guard let site = host.split(separator: ".").dropLast().last else { return host }
        return site.prefix(1).uppercased() + site.dropFirst()
    }
}
