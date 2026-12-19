import Testing
@testable import NoteCalCore

private typealias Amount = EntryBuilders.Amount

private let macros = Macros(kcal: 100, protein: 1, fat: 1, carbs: 1)
private let slice = FatSecretServing(servingId: "slice", description: "1 slice", macros: macros)
private let bar = FatSecretServing(servingId: "bar", description: "1 bar", metricAmount: 45.4, metricUnit: "g", macros: macros)
private let pack = FatSecretServing(servingId: "pack", description: "1 pack", metricAmount: 182, metricUnit: "g", macros: macros)

@Test func amountStartsWithTheFirstGramServing() {
    let amount = Amount(servings: [slice, bar, pack])
    #expect(amount.servingId == "bar" && amount.text == "45" && amount.customGrams == nil && amount.isScalable)
}

@Test func amountStartsWithTheGivenGrams() {
    #expect(Amount(servings: [bar, pack], grams: 182).servingId == "pack")
    let custom = Amount(servings: [bar, pack], grams: 62.5)
    #expect(custom.servingId == nil && custom.text == "62.5" && custom.customGrams == 62.5)
    #expect(Amount(servings: [], grams: 30).customGrams == 30)
    #expect(Amount(servings: []).customGrams == 100)
}

@Test func amountWithoutAServingWeightCannotScale() {
    let amount = Amount(servings: [slice], grams: 50)
    #expect(!amount.isScalable && amount.servingId == "slice" && amount.customGrams == nil)
}

@Test(arguments: [("80", 80), ("62,5", 62.5), ("", nil), ("0", nil), ("-5", nil), ("1.2.3", nil)] as [(String, Double?)])
func typingReplacesTheServing(text: String, grams: Double?) {
    var amount = Amount(servings: [bar])
    amount.type(text)
    #expect(amount.servingId == nil && amount.customGrams == grams)
}

// SwiftUI writes a field's unchanged text back when it gets focus.
@Test func typingTheSameTextKeepsTheServing() {
    var amount = Amount(servings: [bar])
    amount.type("45")
    #expect(amount.servingId == "bar")
}

@Test(arguments: [(.g, "45", "55", "35"), (.oz, "2", "2.50", "1.50"), (.lbs, "1", "1.10", "0.90"),
                  (.g, "5", "15", "1"), (.oz, "0.2", "0.70", "0.10"), (.g, "", "110", "90")]
    as [(QuantityUnits.QuantityUnit, String, String, String)])
func stepsFollowTheUnit(unit: QuantityUnits.QuantityUnit, text: String, up: String, down: String) {
    var amount = Amount(servings: [bar])
    amount.convert(to: unit)
    amount.type(text)
    var lower = amount
    amount.step(up: true)
    lower.step(up: false)
    #expect(amount.text == up && lower.text == down && amount.servingId == nil)
}

@Test func convertingKeepsTheServingAndItsExactWeight() {
    var amount = Amount(servings: [bar])
    amount.convert(to: .oz)
    #expect(amount.text == "1.60" && amount.servingId == "bar")
    amount.convert(to: .g)
    #expect(amount.text == "45" && amount.servingId == "bar")
}

@Test func customGramsConvertFromTheUnit() {
    var amount = Amount(servings: [bar])
    amount.convert(to: .oz)
    amount.type("3")
    #expect(amount.customGrams == 85.05)
}
