import Foundation
@testable import NoteCalCore
import Testing

struct ItemMathTests {
    private let macros = Macros(kcal: 95, protein: 0.5, fat: 0.3, carbs: 25.1, fiber: 4.4, sodium: 3, water: 151)

    private func item(qty: Double = 100, unit: String = "g", servings: Double? = nil, fsServings: [FatSecretServing]? = nil) -> FoodItem {
        FoodItem(id: "i", entryId: "e", label: "Apple", qty: qty, unit: unit, servings: servings, source: .ai, sourceId: "",
                 macros: macros, confidence: 0.9, fsServings: fsServings)
    }

    @Test func editsKeepTheFirstValuesAndRevertOneByOne() {
        let edited = ItemMath.setting(.protein, to: 9, in: ItemMath.setting(.kcal, to: 200, in: item()))
        #expect(edited.macros.kcal == 200 && edited.macros.protein == 9 && edited.originalMacros == macros)
        let half = ItemMath.reverting(.kcal, in: edited)
        #expect(half.macros.kcal == 95 && half.macros.protein == 9 && half.originalMacros == macros)
        #expect(ItemMath.reverting(.protein, in: half) == item())
        #expect(ItemMath.revertingAll(edited) == item())
    }

    @Test func ignoresInvalidEditsAndReverts() {
        for value in [-1, .nan, .infinity] { #expect(ItemMath.setting(.kcal, to: value, in: item()) == item()) }
        #expect(ItemMath.reverting(.kcal, in: item()) == item() && ItemMath.revertingAll(item()) == item())
        let sugar = ItemMath.setting(.sugar, to: 5, in: item())
        #expect(ItemMath.reverting(.sugar, in: sugar) == sugar)
        #expect(ItemMath.revertingAll(sugar) == item())
    }

    @Test func servingsScaleEveryNutrientLikeRN() {
        let scaled = ItemMath.setting(.servings(1.5), in: ItemMath.setting(.kcal, to: 95, in: item()))
        #expect(scaled.macros == Macros(kcal: 143, protein: 0.8, fat: 0.5, carbs: 37.7, fiber: 6.6, sodium: 5, water: 227))
        #expect(scaled.servings == 1.5 && scaled.originalMacros == nil && scaled.qty == 100)
        #expect(ItemMath.setting(.servings(3), in: scaled).macros.kcal == 286)
    }

    @Test func portionsScaleByWeightWhenItIsKnown() {
        let portion = CommonPortion(label: "1 large", grams: 250)
        #expect(ItemMath.setting(.portions(2, portion), in: item()).servings == 5)
        #expect(ItemMath.setting(.portions(2, portion), in: item(unit: "cup")).servings == 2)
    }

    @Test func weightReplacesTheQuantity() {
        let changed = ItemMath.setting(.weight(50, .g), in: item(servings: 2))
        #expect(changed.qty == 50 && changed.unit == "g" && changed.servings == 1 && changed.macros.kcal == 24)
        let ounces = ItemMath.setting(.weight(1, .lbs), in: item(qty: 16, unit: "ounces"))
        #expect(ounces.unit == "lbs" && ounces.macros.kcal == 95)
        #expect(ItemMath.setting(.weight(50, .g), in: item(unit: "cup")) == item(unit: "cup"))
    }

    @Test func fatSecretServingScalesTheCurrentMacros() {
        func serving(_ id: String, _ amount: Double?, _ unit: String?) -> FatSecretServing {
            FatSecretServing(servingId: id, description: id, metricAmount: amount, metricUnit: unit, macros: Macros(kcal: 999, protein: 9, fat: 9, carbs: 9))
        }
        let servings = [serving("same", 100, "g"), serving("large", 250, "g"), serving("oz", 1, "oz"), serving("spoon", 15, "ml"), serving("none", nil, nil)]
        let edited = ItemMath.setting(.kcal, to: 200, in: item(servings: 2, fsServings: servings))
        let large = ItemMath.setting(.fatSecret(2, servingID: "large"), in: edited)
        #expect(large.macros.kcal == 500 && large.macros.protein == 1.3 && large.originalMacros == nil)
        #expect(large.servings == 5 && large.qty == 100 && large.unit == "g")
        #expect(ItemMath.setting(.fatSecret(2, servingID: "same"), in: edited) == edited)
        #expect(ItemMath.setting(.fatSecret(1, servingID: "oz"), in: edited).macros.kcal == 28)
        for id in ["none", "missing"] { #expect(ItemMath.setting(.fatSecret(1, servingID: id), in: edited) == edited) }
        #expect(ItemMath.setting(.fatSecret(2, servingID: "spoon"), in: item(qty: 60, unit: "ml", fsServings: servings)).servings == 0.5)
        #expect(ItemMath.setting(.fatSecret(2, servingID: "large"), in: item(qty: 0, unit: "serving", fsServings: servings)).servings == 2)
    }

    @Test(arguments: [
        (182, "g", nil, .g, "182"), (181.6, "g", nil, .g, "182"), (100, "grams", 1.5, .g, "150"), (1.333, "oz", 3, .oz, "4.00"),
        (182, "g", nil, .oz, "6.42"), (182, "g", 2, .servings, "2"), (1, "cup", nil, .servings, "1"), (1, "cup", nil, .g, nil),
    ] as [(Double, String, Double?, QuantityUnits.QuantityUnit, String?)])
    func amountTextShowsTheCurrentAmount(qty: Double, unit: String, servings: Double?, chosen: QuantityUnits.QuantityUnit, expected: String?) {
        #expect(ItemMath.amountText(of: item(qty: qty, unit: unit, servings: servings), in: chosen) == expected)
    }

    @Test(arguments: [
        (182, "g", nil, .g), (181.6, "g", nil, .g), (100, "grams", 1.5, .g), (1.333, "oz", 3, .oz), (182, "g", 2, .servings),
        (100, "g", 1.333, .servings), (1, "cup", nil, .servings),
    ] as [(Double, String, Double?, QuantityUnits.QuantityUnit)])
    func savingTheShownAmountChangesNothing(qty: Double, unit: String, servings: Double?, chosen: QuantityUnits.QuantityUnit) throws {
        var edited = ItemMath.setting(.protein, to: 9, in: item(qty: qty, unit: unit, servings: servings))
        edited.macros.kcal = 95.4
        let text = try #require(ItemMath.amountText(of: edited, in: chosen))
        let quantity = try #require(ItemMath.quantity(from: text, in: chosen, of: edited))
        #expect(ItemMath.setting(quantity, in: edited) == edited)
    }

    @Test func typedAmountsAreUsedAsTyped() {
        #expect(ItemMath.quantity(from: "50", in: .g, of: item()) == .weight(50, .g))
        #expect(ItemMath.quantity(from: "1.5", in: .servings, of: item()) == .servings(1.5))
        for text in ["", "0", "."] { #expect(ItemMath.quantity(from: text, in: .g, of: item()) == nil) }
    }

    @Test(arguments: [0, -1, .nan, .infinity]) func ignoresInvalidQuantities(amount: Double) {
        #expect(ItemMath.setting(.servings(amount), in: item()) == item())
        #expect(ItemMath.setting(.weight(amount, .g), in: item()) == item())
    }

    @Test(arguments: [
        (182, "g", nil, "182g"), (1.5, "oz", 1, "1.50oz"), (182, "g", 2, "×2"), (1, "cup", nil, "×1"), (1, "cup", 1.25, "×1.3"),
    ] as [(Double, String, Double?, String)])
    func quantityText(qty: Double, unit: String, servings: Double?, expected: String) {
        #expect(ItemMath.quantityText(item(qty: qty, unit: unit, servings: servings)) == expected)
    }

    @Test func waterAndTotals() {
        var water = item()
        water.macros = Macros(kcal: 0, protein: 0, fat: 0, carbs: 0, water: 250)
        #expect(ItemMath.isWater(water) && !ItemMath.isWater(item()))
        #expect(ItemMath.total(.kcal, of: [item(servings: 2), item()]) == 190 && ItemMath.total(.sugar, of: [item()]) == 0)
    }
}

struct IngredientEditTests {
    private let cup = FatSecretServing(servingId: "cup", description: "1 cup", metricAmount: 200, metricUnit: "g",
                                       macros: Macros(kcal: 100, protein: 8, fat: 2.5, carbs: 12))
    private let half = FatSecretServing(servingId: "half", description: "1/2 cup", metricAmount: 100, metricUnit: "g",
                                        macros: Macros(kcal: 50, protein: 4, fat: 1.25, carbs: 6))

    private func milk(kcal: Double, grams: Double, servings: [FatSecretServing]?) -> CustomMealItem {
        CustomMealItem(id: "m", label: "Milk", source: .fs, sourceId: "42", servingGrams: grams,
                       macros: Macros(kcal: kcal, protein: 8, fat: 2.5, carbs: 12), fsServings: servings, fsSelectedServingId: "cup")
    }

    private func macros(_ food: DatabaseSearchResult, _ amount: EntryBuilders.Amount) -> Macros {
        EntryBuilders.entry(fromSearch: food, servingId: amount.servingId, servingGrams: amount.customGrams, entryId: "", date: "",
                            now: .distantPast).items[0].macros
    }

    @Test func untouchedIngredientsKeepTheirServings() {
        let (food, amount) = milk(kcal: 100, grams: 200, servings: [cup, half]).editable
        #expect(food.fsServings == [cup, half] && food.foodId == "42" && amount.servingId == "cup")
    }

    @Test func handEditsScaleWithTheAmount() throws {
        var (food, amount) = milk(kcal: 300, grams: 200, servings: [cup, half]).editable
        #expect(macros(food, amount) == Macros(kcal: 300, protein: 8, fat: 2.5, carbs: 12))
        amount.select(try #require(food.fsServings?.last))
        #expect(macros(food, amount) == Macros(kcal: 150, protein: 4, fat: 1.25, carbs: 6))
        amount.type("400")
        #expect(macros(food, amount).kcal == 600)
    }

    @Test(arguments: [nil, []] as [[FatSecretServing]?]) func ingredientsWithoutAReferenceScaleFromThemselves(servings: [FatSecretServing]?) {
        var (food, amount) = milk(kcal: 41, grams: 33, servings: servings).editable
        #expect(amount.customGrams == 33 && macros(food, amount).kcal == 41)
        amount.type("66")
        #expect(macros(food, amount) == Macros(kcal: 82, protein: 16, fat: 5, carbs: 24))
    }

    @Test func databaseIngredientsKeepTheirReference() {
        let per100g = Macros(kcal: 130, protein: 2.7, fat: 0.3, carbs: 28)
        let rice = CustomMealItem(id: "r", label: "Rice", source: .fdc, sourceId: "7", servingGrams: 150,
                                  macros: Macros(kcal: 195, protein: 4.1, fat: 0.5, carbs: 42), macrosPer100g: per100g)
        #expect(rice.editable.food.macrosPer100g == per100g && rice.editable.food.fdcId == 7)
    }
}

struct NutritionFactsTests {
    @Test func addsItemsAndShowsMissingValuesAsZero() {
        let item = CustomMealItem(id: "1", label: "Yogurt", source: .fs, sourceId: "", servingGrams: 100,
                                  macros: Macros(kcal: 100.4, protein: 5.25, fat: 2, carbs: 10, sodium: 40.6),
                                  extendedNutrients: ExtendedNutrients(saturatedFat: 1.16, vitaminA: 12.5))
        var plain = item
        plain.extendedNutrients = nil
        let facts = NutritionFacts(items: [item, plain])
        #expect(facts.calories == "201")
        #expect(facts.main.map(\.value) == ["4g", "1.2g", "0g", "0mg", "81mg", "20g", "0g", "0g", "10.5g"])
        #expect(facts.vitamins.map(\.value) == ["13mcg", "0mg", "0mg", "0mg", "0mg"])
    }
}

struct SourceTextTests {
    @Test(arguments: [
        ("AI estimate based on typical homemade beef stew values", true), ("ai-estimate", true), ("AI-generated estimate", true),
        ("USDA values, portion estimated", false), ("Thai Express, estimated portion", false), ("USDA FoodData Central", false), ("", false),
    ])
    func aiEstimate(text: String, expected: Bool) {
        #expect(SourceText.isAIEstimate(text) == expected)
    }

    private func link(_ text: String, _ url: String?) -> SourceText.Part { .init(text: text, isLink: true, url: url.flatMap(URL.init)) }
    private func plain(_ text: String) -> SourceText.Part { .init(text: text, isLink: false, url: nil) }

    @Test func findsBothKindsOfLinks() {
        #expect(SourceText.parts(of: "USDA") == [plain("USDA")] && SourceText.parts(of: "").isEmpty)
        #expect(SourceText.parts(of: #"See [A](https://a.com/x?q=pie+(raw)&t=1) or <A href='https://b.org' target="_blank">B</a>."#)
            == [plain("See "), link("A", "https://a.com/x?q=pie+(raw)&t=1"), plain(" or "), link("B", "https://b.org"), plain(".")])
    }

    @Test func onlyOpensHTTPS() {
        #expect(SourceText.parts(of: "[A](http://a.com)[B](javascript:x)") == [link("A", nil), link("B", nil)])
    }

    @Test(arguments: [
        ("https://fdc.nal.usda.gov/x", "USDA FDC"), ("https://www.usda.gov", "USDA"), ("https://example.com", "Example"),
        ("https://platform.fatsecret.com", "FatSecret"), ("https://www.chipotle.com/menu", "Chipotle"),
        ("https://www.gov.uk/x", "UK Food Data"), ("https://notusda.gov", "Notusda"), ("https://localhost", "localhost"),
    ])
    func labels(url: String, expected: String) throws {
        #expect(SourceText.label(for: try #require(URL(string: url))) == expected)
    }
}
