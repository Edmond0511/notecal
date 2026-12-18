import Foundation
import Testing
@testable import NoteCalCore

struct NutritionCacheKeyTests {
    @Test(arguments: [
        ("Chicken Breast", "chicken breast"),
        ("  rice  ", "rice"),
        ("- eggs", "eggs"), ("•toast", "toast"), ("*  jam", "jam"), ("-- eggs", "- eggs"),
        ("two\t\n eggs", "two eggs"),
        ("eggs ,toast,jam", "eggs, toast, jam"),
        ("eggs!?.", "eggs"), ("eggs. toast", "eggs. toast"),
    ])
    func normalizes(input: String, expected: String) {
        #expect(NutritionCacheKey.normalize(input) == expected)
    }

    @Test func storageKeyIsScopedByUser() {
        #expect(NutritionCacheKey.storageKey(userId: nil, foodText: "- Eggs.") == "nutrition-cache:anon:eggs")
        #expect(NutritionCacheKey.storageKey(userId: "u1", foodText: "Eggs") == "nutrition-cache:u1:eggs")
    }

    @Test func constants() {
        #expect(NutritionCacheKey.ttl == 604_800)
        #expect(NutritionCacheKey.minConfidence == 0.6)
    }

    func response(_ confidences: [Double], kcal: Double = 500, protein: Double = 10, fat: Double = 10, carbs: Double = 0) -> NutritionResolveResponse {
        let items = confidences.map {
            FoodItem(id: "", entryId: "", label: "x", qty: 1, unit: "g", source: .ai, sourceId: "",
                     macros: Macros(kcal: 0, protein: 0, fat: 0, carbs: 0), confidence: $0)
        }
        return NutritionResolveResponse(resolved: items, totals: Macros(kcal: kcal, protein: protein, fat: fat, carbs: carbs))
    }

    @Test func confidenceScore() {
        #expect(NutritionCacheKey.confidenceScore(response([])) == 0)
        #expect(NutritionCacheKey.confidenceScore(response([0.7, 0.9])) == 0.8)
        #expect(NutritionCacheKey.confidenceScore(response([0.7, 0.9], kcal: 2500)) == 0.64)
        #expect(NutritionCacheKey.confidenceScore(response([0.7, 0.9], carbs: 5)) == 0.88)
        #expect(NutritionCacheKey.confidenceScore(response([0.8, 0.8])) == 0.72)
        #expect(NutritionCacheKey.confidenceScore(response([0.95], carbs: 5)) == 1.0)
    }
}
