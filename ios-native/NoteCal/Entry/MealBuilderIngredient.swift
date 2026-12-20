import NoteCalKit
import SwiftUI

/// Edits an ingredient, or removes it.
struct MealBuilderIngredient: View {
    @Environment(\.dismiss) private var dismiss
    let item: CustomMealItem
    /// Nil removes the ingredient.
    let onChange: (CustomMealItem?) -> Void
    @State private var pick: SearchPick

    init(item: CustomMealItem, onChange: @escaping (CustomMealItem?) -> Void) {
        (self.item, self.onChange) = (item, onChange)
        _pick = State(initialValue: SearchPick(ingredient: item))
    }

    var body: some View {
        NavigationStack {
            SearchDetailView(pick: pick, buttonTitle: "Update", onRemove: { finish(nil) }) { finish($0 == pick ? item : updated(with: $0)) }
                .navigationTitle(item.label)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
    }

    /// Keeps the food data of the original, which `pick` may have scaled.
    private func updated(with pick: SearchPick) -> CustomMealItem {
        let picked = pick.mealItem
        var item = item
        item.setAmount(grams: picked.servingGrams, servingId: picked.fsSelectedServingId)
        item.macros = picked.macros
        return item
    }

    private func finish(_ item: CustomMealItem?) {
        onChange(item)
        dismiss()
    }
}

private extension SearchPick {
    init(ingredient item: CustomMealItem) {
        let (food, amount) = item.editable
        self.init(food)
        self.amount = amount
    }
}

#Preview {
    MealBuilderIngredient(item: CustomMealItem(id: "1", label: "Rice", source: .fdc, sourceId: "1", servingGrams: 150,
                                               macros: Macros(kcal: 195, protein: 4.1, fat: 0.5, carbs: 42))) { _ in }
}
