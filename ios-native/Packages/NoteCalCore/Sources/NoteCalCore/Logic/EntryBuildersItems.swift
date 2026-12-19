import Foundation

extension EntryBuilders {
    /// RN `Partial<Macros>`: nil keeps the calculated value.
    public struct MacroOverrides: Equatable, Sendable {
        public var kcal, protein, fat, carbs, fiber, sugar, sodium, potassium: Double?

        public init(kcal: Double? = nil, protein: Double? = nil, fat: Double? = nil, carbs: Double? = nil,
                    fiber: Double? = nil, sugar: Double? = nil, sodium: Double? = nil, potassium: Double? = nil) {
            (self.kcal, self.protein, self.fat, self.carbs) = (kcal, protein, fat, carbs)
            (self.fiber, self.sugar, self.sodium, self.potassium) = (fiber, sugar, sodium, potassium)
        }

        func applied(to macros: Macros) -> Macros {
            Macros(kcal: kcal ?? macros.kcal, protein: protein ?? macros.protein, fat: fat ?? macros.fat, carbs: carbs ?? macros.carbs,
                   fiber: fiber ?? macros.fiber, sugar: sugar ?? macros.sugar, sodium: sodium ?? macros.sodium,
                   potassium: potassium ?? macros.potassium, water: macros.water)
        }
    }

    struct Provider {
        let citation: Citation
        let database: String
        let dataSource: String

        init(source: FoodSource, sourceId: String, name: String) {
            switch source {
            case .fs:
                let query = name.addingPercentEncoding(withAllowedCharacters: uriComponentAllowed) ?? ""
                citation = Citation(provider: "FatSecret", url: "https://www.fatsecret.com/calories-nutrition/search?q=\(query)")
                (database, dataSource) = ("FatSecret database", "[Powered by fatsecret Platform API](https://platform.fatsecret.com)")
            case .fdc:
                citation = Citation(provider: "USDA FoodData Central",
                                    url: "https://fdc.nal.usda.gov/fdc-app.html#/food-details/\(sourceId)/nutrients")
                (database, dataSource) = ("USDA FoodData Central", "USDA FoodData Central (FDC)")
            default:
                citation = Citation(provider: "Open Food Facts", url: "https://world.openfoodfacts.org/product/\(sourceId)")
                (database, dataSource) = ("Open Food Facts", "Open Food Facts (OFF)")
            }
        }
    }

    /// The characters JS `encodeURIComponent` leaves alone.
    private static let uriComponentAllowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")

    static func defaultServing(_ servings: [FatSecretServing]) -> FatSecretServing {
        servings.first { $0.metricUnit == "g" } ?? servings[0]
    }

    static func fatSecretItem(id: String, entryId: String, name: String, brand: String?, foodId: String, servings: [FatSecretServing],
                              serving: FatSecretServing, grams: Double? = nil, intro: String = "") -> FoodItem {
        let provider = Provider(source: .fs, sourceId: foodId, name: name)
        var item = FoodItem(
            id: id, entryId: entryId, label: name, brand: brand, qty: serving.metricAmount ?? 0, unit: serving.metricUnit ?? "serving",
            source: .fs, sourceId: foodId, macros: serving.macros, confidence: 0.95, citations: [provider.citation],
            fsServings: servings, fsSelectedServingId: serving.servingId)
        var amount = serving.description
        if let grams, grams > 0, let servingGrams = serving.metricAmount, servingGrams > 0, grams != servingGrams {
            let scale = grams / servingGrams
            item.macros = scaled(serving.macros) { $0 * scale }
            (item.qty, item.unit, item.fsSelectedServingId) = (grams, "g", nil)
            amount = "\(NumberFormat.jsString(grams))g"
        }
        item.originalMacros = item.macros
        item.reasoning = NutritionReasoning(interpretation: "\(intro)• Nutrition data from \(provider.database)\n• Serving: \(amount)",
                                            assumptions: [], dataSource: provider.dataSource)
        return item
    }

    /// FDC and Open Food Facts results, which only exist in recently logged items from old data.
    static func per100gItem(id: String, entryId: String, result: DatabaseSearchResult, grams: Double) -> FoodItem {
        let isFDC = result.source == .fdc
        let sourceId = isFDC ? result.fdcId.map(String.init) : result.offId
        // RN interpolates a missing id into the link as "undefined".
        let provider = Provider(source: isFDC ? .fdc : .off, sourceId: sourceId ?? "undefined", name: result.name)
        return FoodItem(
            id: id, entryId: entryId, label: result.name, brand: result.brand, qty: grams, unit: "g", source: result.source,
            sourceId: sourceId ?? "",
            macros: result.macrosPer100g.map { scaled($0) { $0 * grams / 100 } } ?? Macros(kcal: 0, protein: 0, fat: 0, carbs: 0),
            confidence: 0.95, citations: [provider.citation],
            reasoning: NutritionReasoning(
                interpretation: "Database search: \(result.name)",
                assumptions: ["Nutrition data from \(provider.database) database", "Serving size: \(NumberFormat.jsString(grams))g",
                              "Values scaled from per-100g data"],
                dataSource: provider.dataSource),
            commonPortions: result.portions?.isEmpty == false ? result.portions : nil,
            extendedNutrientsPer100g: result.extendedNutrientsPer100g.map(dictionary))
    }

    /// Water is dropped, as in RN.
    private static func scaled(_ macros: Macros, by scale: @escaping (Double) -> Double) -> Macros {
        let whole = { NumberFormat.jsRound(scale($0)) }
        let tenth = { NumberFormat.jsRound(scale($0) * 10) / 10 }
        return Macros(kcal: whole(macros.kcal), protein: tenth(macros.protein), fat: tenth(macros.fat), carbs: tenth(macros.carbs),
                      fiber: macros.fiber.map(tenth), sugar: macros.sugar.map(tenth),
                      sodium: macros.sodium.map(whole), potassium: macros.potassium.map(whole))
    }

    private static func dictionary(_ nutrients: ExtendedNutrients) -> [String: Double] {
        Mirror(reflecting: nutrients).children.reduce(into: [:]) { result, child in
            if let name = child.label, let value = child.value as? Double { result[name] = value }
        }
    }
}
