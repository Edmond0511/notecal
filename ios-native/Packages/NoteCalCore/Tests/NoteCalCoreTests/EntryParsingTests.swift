import Foundation
import Testing
@testable import NoteCalCore

struct EntryParsingTests {
    @Test(arguments: [
        ("water 500ml", 500.0), ("Water 500 ML", 500), ("water, 250", 250), ("water 1l", 1000), ("water 1.5L", 1500),
        ("water 8oz", 237), ("sparkling water 1l", 1000), ("Mineral H2O 330ml", 330), ("agua 200", 200),
        ("500ml water", 500), ("1l sparkling water", 1000), ("12 oz of still water", 355), ("250 of water", 250),
    ])
    func parsesWater(text: String, ml: Double) {
        #expect(EntryParsing.waterAmountMl(text) == ml)
    }

    @Test(arguments: ["water", "500ml", "water bottle 500ml", "coconut water 300ml", "water 500 cups", "water 500ml please"])
    func rejectsNonWater(text: String) {
        #expect(EntryParsing.waterAmountMl(text) == nil)
    }

    @Test func waterItemIsLocalZeroCalorie() {
        let item = EntryParsing.waterItem(entryId: "42", amountMl: 500)
        #expect(item.id == "42-water")
        #expect(item.unit == "mL" && item.source == .local && item.sourceId == "water" && item.confidence == 1)
        #expect(item.macros == Macros(kcal: 0, protein: 0, fat: 0, carbs: 0, water: 500))
    }

    @Test func freeformLinesAreEveryNonEmptyLine() {
        let doc = "  eggs \n\n- toast\n   \n\u{2014} coffee"
        #expect(EntryParsing.entryLines(in: doc, mode: .freeform) == ["eggs", "- toast", "\u{2014} coffee"])
        #expect(EntryParsing.foodText(fromLine: "  eggs  ", mode: .freeform) == "eggs")
        #expect(EntryParsing.foodText(fromLine: "- toast", mode: .freeform) == "- toast")
        #expect(EntryParsing.foodText(fromLine: "   ", mode: .freeform) == nil)
    }

    @Test func dashLinesNeedDashOrEmDash() {
        let doc = "Breakfast\n- eggs\n  -toast\n\u{2014} coffee\n-\nnotes"
        #expect(EntryParsing.entryLines(in: doc, mode: .dash) == ["- eggs", "-toast", "\u{2014} coffee", "-"])
        #expect(EntryParsing.foodText(fromLine: "- eggs", mode: .dash) == "eggs")
        #expect(EntryParsing.foodText(fromLine: "-toast", mode: .dash) == "toast")
        #expect(EntryParsing.foodText(fromLine: "\u{2014} coffee", mode: .dash) == "coffee")
        #expect(EntryParsing.foodText(fromLine: "-  ", mode: .dash) == nil)
        #expect(EntryParsing.foodText(fromLine: "Breakfast", mode: .dash) == nil)
    }

    @Test func assignsIdsAndMapsSources() {
        func item(id: String, source: FoodSource) -> FoodItem {
            FoodItem(id: id, entryId: "old", label: "x", qty: 1, unit: "g", source: source, sourceId: "",
                     macros: Macros(kcal: 0, protein: 0, fat: 0, carbs: 0), confidence: 0.9)
        }
        let items = [item(id: "", source: .usda), item(id: "keep", source: .brand),
                     item(id: "", source: FoodSource(rawValue: "")), item(id: "", source: .fs)]
        let result = EntryParsing.assignItemIds(items, entryId: "e1", now: Date(timeIntervalSince1970: 1_700_000_000.123))

        #expect(result.map(\.id) == ["e1-item-0-1700000000123", "keep", "e1-item-2-1700000000123", "e1-item-3-1700000000123"])
        #expect(result.allSatisfy { $0.entryId == "e1" })
        #expect(result.map(\.source) == [.fdc, .brand, .ai, .fs])
    }
}
