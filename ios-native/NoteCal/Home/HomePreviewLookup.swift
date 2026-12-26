#if DEBUG
import Foundation
import NoteCalKit

/// Splits an entry into foods as the real lookup does, so previews never spend Gemini credits. Text with "bad" fails.
struct PreviewNutrition: NutritionResolving {
    private struct Food {
        let key, name: String
        let grams: Double
        let macros: Macros
        let site, page: String
        let logo: LookupSource

        init(_ key: String, _ name: String, _ grams: Double, _ macros: (Double, Double, Double, Double), _ site: String, _ page: String, _ logo: LookupSource) {
            (self.key, self.name, self.grams, self.site, self.page, self.logo) = (key, name, grams, site, page, logo)
            self.macros = Macros(kcal: macros.0, protein: macros.1, fat: macros.2, carbs: macros.3)
        }

        init(_ key: String, _ name: String, _ grams: Double, _ macros: (Double, Double, Double, Double), usda id: Int) {
            self.init(key, name, grams, macros, "USDA FoodData Central", "https://fdc.nal.usda.gov/food-details/\(id)/nutrients", .usda)
        }
    }

    private static let foods = [
        Food("banana", "Banana", 118, (105, 1.3, 0.4, 27), usda: 173944),
        Food("grap", "Grapes", 151, (104, 1.1, 0.2, 27), usda: 174683),
        Food("egg", "Scrambled eggs", 122, (182, 12, 13, 2), usda: 172187),
        Food("toast", "White toast", 28, (81, 2.5, 1.1, 15), usda: 174925),
        Food("oj", "Orange juice", 248, (112, 1.7, 0.5, 26), usda: 169098),
        Food("big mac", "Big Mac", 215, (580, 25, 34, 45), "McDonald's", "https://www.mcdonalds.com/us/en-us/product/big-mac.html", .mcdonalds),
        Food("chick-fil-a", "Spicy Deluxe Sandwich", 220, (550, 33, 25, 47), "Chick-fil-A", "https://www.chick-fil-a.com/menu/entrees/spicy-deluxe-sandwich", .chickFilA),
        Food("chipotle", "Chicken Burrito Bowl", 560, (830, 49, 36, 86), "Chipotle", "https://www.chipotle.com/nutrition-calculator", .openFoodFacts),
    ]

    func resolve(text: String, onSources: @escaping @Sendable ([LookupSource]) async -> Void) async throws -> NutritionResolveResponse {
        try await Task.sleep(for: .seconds(1.5))
        let logos = Self.parts(of: text).flatMap { $0.foods.isEmpty ? [.usda, .openFoodFacts] : $0.foods.map(\.logo) }
        await onSources(logos.reduce(into: []) { if !$0.contains($1) { $0.append($1) } })
        return try await resolve(text: text)
    }

    func resolve(text: String) async throws -> NutritionResolveResponse {
        try await Task.sleep(for: .seconds(0.6))
        let items = Self.parts(of: text).flatMap { part in part.foods.isEmpty ? [Self.unknown(part.text)] : part.foods.map(Self.item) }
        let totals = items.map(\.macros).reduce(Macros(kcal: 0, protein: 0, fat: 0, carbs: 0)) {
            Macros(kcal: $0.kcal + $1.kcal, protein: $0.protein + $1.protein, fat: $0.fat + $1.fat, carbs: $0.carbs + $1.carbs)
        }
        return NutritionResolveResponse(resolved: items, totals: totals, errors: text.contains("bad") ? ["failed"] : nil,
                                        mealName: items.map(\.label).formatted(.list(type: .and).locale(Locale(identifier: "en_US"))))
    }

    private static func parts(of text: String) -> [(text: String, foods: [Food])] {
        text.split(separator: /,|\+|&|\band\b/.ignoresCase()).compactMap { part in
            let part = part.trimmingCharacters(in: .whitespaces)
            return part.isEmpty ? nil : (part, foods.filter { part.localizedCaseInsensitiveContains($0.key) })
        }
    }

    private static func item(_ food: Food) -> FoodItem {
        item(food.name, food.grams, food.macros, confidence: 0.9, reasoning: NutritionReasoning(
            interpretation: "A usual serving of \(food.name).", assumptions: ["No amount was given, so a usual serving was used"],
            portionNotes: "Counted as \(Int(food.grams)) g.", dataSource: "[\(food.site)](\(food.page))",
            confidenceExplanation: "High confidence, matched on \(food.site)",
            confidenceAnalysis: "The numbers come from \(food.site). You gave no amount, so \(Int(food.grams)) g was assumed."
        ))
    }

    private static func unknown(_ text: String) -> FoodItem {
        item(text, 100, Macros(kcal: 200, protein: 6, fat: 5, carbs: 12), confidence: 0.5, reasoning: NutritionReasoning(
            interpretation: "Sample numbers. The preview does not look this food up.", assumptions: [], portionNotes: nil, dataSource: "AI estimate based on typical values",
            confidenceExplanation: "Sample numbers", confidenceAnalysis: "The preview does not look this food up."
        ))
    }

    private static func item(_ name: String, _ grams: Double, _ macros: Macros, confidence: Double, reasoning: NutritionReasoning) -> FoodItem {
        FoodItem(id: "", entryId: "", label: name, qty: grams, unit: "g", source: .ai, sourceId: "", macros: macros, confidence: confidence, reasoning: reasoning,
                 commonPortions: [CommonPortion(label: "1 serving", grams: grams), CommonPortion(label: "100g", grams: 100)])
    }
}
#endif
