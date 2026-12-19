import NoteCalKit
import SwiftUI

/// "flame 150  fish 6g  drop 5g  wheat 12g" under a saved food or an ingredient.
struct SavedEntriesMacros: View {
    let macros: Macros

    var body: some View {
        HStack(spacing: 12) {
            value("Calories", macros.kcal, unit: "", "flame.fill", .onboardingCalories)
            value("Protein", macros.protein, unit: "g", "fish.fill", .onboardingProtein)
            value("Fat", macros.fat, unit: "g", "drop.fill", .onboardingFat)
            value("Carbs", macros.carbs, unit: "g", "laurel.leading", .onboardingCarbs)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.secondary)
    }

    private func value(_ name: String, _ amount: Double, unit: String, _ icon: String, _ color: Color) -> some View {
        let text = NumberFormat.jsString(NumberFormat.jsRound(amount)) + unit
        return HStack(spacing: 4) {
            Image(systemName: icon).font(.caption2).foregroundStyle(color)
            Text(text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) \(text)")
    }
}
