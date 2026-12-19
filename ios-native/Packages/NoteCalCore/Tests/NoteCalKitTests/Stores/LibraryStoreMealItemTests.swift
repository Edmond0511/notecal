import NoteCalCore
import Testing
@testable import NoteCalKit

struct LibraryStoreMealItemTests {
    private let cup = FatSecretServing(servingId: "cup", description: "1 cup", metricAmount: 200, metricUnit: "ml",
                                       macros: Macros(kcal: 100, protein: 8, fat: 2.5, carbs: 12, sodium: 101))
    private let portion = FatSecretServing(servingId: "g", description: "50 g", metricAmount: 50, metricUnit: "g",
                                           macros: Macros(kcal: 33, protein: 1.25, fat: 1, carbs: 5, fiber: 0.5),
                                           extendedNutrients: ["iron": 1.111, "saturatedFat": 0.5])

    private func milk(_ servings: [FatSecretServing]?) -> DatabaseSearchResult {
        DatabaseSearchResult(foodId: "42", source: .fs, name: "Milk", brand: "Farm", fsServings: servings)
    }

    @Test func searchResultsDefaultToTheGramServing() {
        let item = CustomMealItem(search: milk([cup, portion]))
        #expect(item.label == "Milk" && item.brand == "Farm" && item.source == .fs && item.sourceId == "42")
        #expect(item.servingGrams == 50 && item.fsSelectedServingId == "g" && item.servingLabel == "50 g")
        #expect(item.macros == Macros(kcal: 33, protein: 1.3, fat: 1, carbs: 5, fiber: 0.5))
        #expect(item.extendedNutrients == ExtendedNutrients(saturatedFat: 0.5, iron: 1.11) && item.fsServings == [cup, portion])
        #expect(CustomMealItem(search: milk([cup])).id != item.id)
    }

    @Test func customGramsScaleTheChosenServing() {
        let item = CustomMealItem(search: milk([portion, cup]), servingId: "cup", grams: 300)
        #expect(item.macros == Macros(kcal: 150, protein: 12, fat: 3.8, carbs: 18, sodium: 152))
        #expect(item.servingGrams == 300 && item.fsSelectedServingId == "cup" && item.servingLabel == nil && item.extendedNutrients == nil)
    }

    @Test func olderResultsScaleFromPer100g() {
        let result = DatabaseSearchResult(fdcId: 7, source: .fdc, name: "Rice", macrosPer100g: Macros(kcal: 130, protein: 2.7, fat: 0.3, carbs: 28),
                                          extendedNutrientsPer100g: ExtendedNutrients(iron: 0.2), defaultServingG: 150)
        var item = CustomMealItem(search: result)
        #expect(item.sourceId == "7" && item.servingGrams == 150 && item.macros == Macros(kcal: 195, protein: 4.1, fat: 0.5, carbs: 42))
        #expect(item.extendedNutrients == ExtendedNutrients(iron: 0.3))
        // Going through a tiny amount must not lose precision.
        item.setAmount(grams: 1, servingId: nil)
        item.setAmount(grams: 200, servingId: nil)
        #expect(item.macros.kcal == 260 && item.extendedNutrients?.iron == 0.4)
    }

    @Test func servingsWithoutAWeightCountAs100g() {
        let slice = FatSecretServing(servingId: "s", description: "1 slice", macros: Macros(kcal: 80, protein: 3, fat: 1, carbs: 14))
        var item = CustomMealItem(barcode: BarcodeProduct(barcode: "1", foodId: "9", name: "Bread", servings: [slice]))
        #expect(item.sourceId == "9" && item.servingGrams == 100 && item.macros.kcal == 80 && item.servingLabel == "1 slice")
        item.setAmount(grams: 200, servingId: "s")
        #expect(item.macros.kcal == 160)
    }

    @Test func itemsWithoutAReferenceScaleFromThemselves() {
        var item = CustomMealItem(id: "i", label: "Old", source: .off, sourceId: "1", servingGrams: 50, macros: Macros(kcal: 40, protein: 1, fat: 1, carbs: 2))
        item.setAmount(grams: 100, servingId: nil)
        #expect(item.macros == Macros(kcal: 80, protein: 2, fat: 2, carbs: 4) && item.servingGrams == 100)
        (item.servingGrams, item.macros.kcal) = (0, 80)
        item.setAmount(grams: 10, servingId: nil)
        #expect(item.macros.kcal == 80)
    }

    @Test func factsAddUpTheMeal() {
        var rice = CustomMealItem(id: "r", label: "Rice", source: .fdc, sourceId: "1", servingGrams: 100,
                                  macros: Macros(kcal: 130.4, protein: 2.72, fat: 0.3, carbs: 28, fiber: 0.4, potassium: 35))
        rice.extendedNutrients = ExtendedNutrients(cholesterol: 1.5, vitaminA: 12.4)
        let facts = MealFacts(items: [rice, rice])
        let amounts = Dictionary(uniqueKeysWithValues: facts.lines.map { ($0.name, $0.amount) })
        #expect(facts.kcal == 260.8 && facts.lines.count == 14)
        #expect(amounts["Protein"] == "5.4g" && amounts["Total Carbohydrate"] == "56g" && amounts["Dietary Fiber"] == "0.8g")
        #expect(amounts["Cholesterol"] == "3mg" && amounts["Vitamin A"] == "25mcg" && amounts["Potassium"] == "70mg" && amounts["Sodium"] == "0mg")
        #expect(MealFacts(items: []).lines.allSatisfy { $0.amount.hasPrefix("0") })
    }
}
