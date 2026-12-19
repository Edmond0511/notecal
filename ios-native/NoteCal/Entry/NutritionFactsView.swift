import NoteCalKit
import SwiftUI

/// The label for one or more foods added together. A missing nutrient shows as 0.
struct NutritionFactsView: View {
    @Environment(\.dismiss) private var dismiss
    let items: [CustomMealItem]

    var body: some View {
        let facts = NutritionFacts(items: items)
        NavigationStack {
            List {
                LabeledContent("Calories", value: facts.calories).font(.title.bold())
                Section { rows(facts.main) }
                Section { rows(facts.vitamins) }
            }
            .navigationTitle("Nutrition Facts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
            }
        }
    }

    private func rows(_ rows: [NutritionFacts.Row]) -> some View {
        ForEach(rows, id: \.label) { row in
            LabeledContent(row.label, value: row.value)
                .fontWeight(row.level == .main ? .semibold : .regular)
                .padding(.leading, row.level == .detail ? 16 : 0)
        }
    }
}

#Preview {
    NutritionFactsView(items: [
        CustomMealItem(id: "1", label: "Yogurt", source: .fs, sourceId: "", servingGrams: 170,
                       macros: Macros(kcal: 150, protein: 15, fat: 4, carbs: 12, sugar: 8.5, sodium: 65),
                       extendedNutrients: ExtendedNutrients(saturatedFat: 2.5, cholesterol: 15, calcium: 190)),
    ])
}
