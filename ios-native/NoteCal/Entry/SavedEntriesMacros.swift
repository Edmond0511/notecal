import NoteCalKit
import SwiftUI

/// Calories, protein, fat and carbs under a saved food or an ingredient.
struct SavedEntriesMacros: View {
    let macros: Macros

    var body: some View {
        HStack(spacing: 12) {
            value("Calories", macros.kcal, unit: "", .kcal)
            value("Protein", macros.protein, unit: "g", .protein)
            value("Fat", macros.fat, unit: "g", .fat)
            value("Carbs", macros.carbs, unit: "g", .carbs)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.secondary)
    }

    private func value(_ name: String, _ amount: Double, unit: String, _ nutrient: ItemMath.Nutrient) -> some View {
        let text = NumberFormat.jsString(NumberFormat.jsRound(amount)) + unit
        return HStack(spacing: 4) {
            NutrientIcon(nutrient, size: 16)
            Text(text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) \(text)")
    }
}
