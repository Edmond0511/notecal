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

    @Test func fatSecretServingReplacesTheMacros() {
        let cup = FatSecretServing(servingId: "2", description: "1 cup", macros: Macros(kcal: 60, protein: 1, fat: 2, carbs: 3))
        let start = item(servings: 3, fsServings: [cup])
        let one = ItemMath.setting(.fatSecret(1, servingID: "2"), in: start)
        #expect(one.macros == cup.macros && one.originalMacros == cup.macros && one.fsSelectedServingId == "2")
        #expect(one.qty == 0 && one.unit == "serving" && one.servings == 1)
        let two = ItemMath.setting(.fatSecret(2, servingID: "2"), in: start)
        #expect(two.macros.kcal == 120 && two.servings == 2 && two.originalMacros == nil)
        #expect(ItemMath.setting(.fatSecret(1, servingID: "9"), in: start) == start)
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
        ("https://platform.fatsecret.com", "Powered by fatsecret Platform API"), ("https://www.chipotle.com/menu", "Chipotle"),
        ("https://notusda.gov", "Notusda"), ("https://localhost", "localhost"),
    ])
    func labels(url: String, expected: String) throws {
        #expect(SourceText.label(for: try #require(URL(string: url))) == expected)
    }
}
