@testable import NoteCalCore
import Testing

struct ConfidenceTextTests {
    private func text(source: FoodSource = .ai, sourceId: String = "", original: Macros? = nil, analysis: String? = nil,
                      explanation: String? = nil, barcode: String? = nil) -> ConfidenceText {
        ConfidenceText(FoodItem(id: "i", entryId: "e", label: "Apple", qty: 100, unit: "g", source: source, sourceId: sourceId,
                                macros: Macros(kcal: 95, protein: 0, fat: 0, carbs: 25), originalMacros: original, confidence: 0.95,
                                reasoning: NutritionReasoning(interpretation: "", assumptions: [], confidenceExplanation: explanation,
                                                              confidenceAnalysis: analysis), barcode: barcode))
    }

    @Test func splitsTheSavedReasons() {
        let new = text(analysis: "Matched. Counted.\n\nRated 95%.", explanation: "Short")
        #expect(new.facts == "Matched. Counted." && new.score == "Rated 95%.")
        let old = text(analysis: "", explanation: "High confidence, AI estimate")
        #expect(old.facts == "High confidence, AI estimate" && old.score.isEmpty)
    }

    @Test func handEditsReplaceTheReasons() {
        let edited = text(original: Macros(kcal: 80, protein: 0, fat: 0, carbs: 25), analysis: "Matched.")
        #expect(edited.facts == "You changed these numbers by hand." && edited.score == "The 95% is for the numbers before your change.")
        #expect(text(original: Macros(kcal: 95, protein: 0, fat: 0, carbs: 25), analysis: "Matched.").facts == "Matched.")
    }

    @Test func explainsFoodsThatWereNotLookedUp() {
        #expect(text(source: .local, sourceId: "water").facts == "Plain water has no calories.")
        #expect(text(source: .fs, barcode: "012").score == "Scanned foods score 95%.")
        #expect(text(source: .fdc).score == "Picked foods score 95%.")
        #expect(text().facts == "The reasons for this score were not saved.")
    }
}
