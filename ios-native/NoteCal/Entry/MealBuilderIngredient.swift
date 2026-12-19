import NoteCalKit
import SwiftUI

/// Changes the amount of an ingredient, or removes it.
struct MealBuilderIngredient: View {
    @Environment(\.dismiss) private var dismiss
    private let original: CustomMealItem
    /// Nil removes the ingredient.
    private let onChange: (CustomMealItem?) -> Void
    @State private var item: CustomMealItem
    @State private var gramsText: String

    init(item: CustomMealItem, onChange: @escaping (CustomMealItem?) -> Void) {
        (original, self.onChange) = (item, onChange)
        _item = State(initialValue: item)
        _gramsText = State(initialValue: NumberFormat.jsString(item.servingGrams))
    }

    private var grams: Double? { WeightFormat.kg(from: gramsText, .metric) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let servings = item.fsServings, !servings.isEmpty {
                        Picker("Serving", selection: Binding { item.fsSelectedServingId } set: { select($0, in: servings) }) {
                            ForEach(servings, id: \.servingId) { Text($0.description).tag(Optional($0.servingId)) }
                        }
                    }
                    LabeledContent("Amount") {
                        HStack(spacing: 4) {
                            TextField("0", text: $gramsText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .onChange(of: gramsText) { _, text in
                                    gramsText = WeightFormat.cleanInput(text)
                                    update()
                                }
                            Text("g")
                        }
                    }
                }
                Section("Nutrition") { MealBuilderDonut(macros: item.macros) }
                Button("Remove from Meal", systemImage: "trash", role: .destructive) { finish(nil) }.foregroundStyle(.red)
            }
            .navigationTitle(item.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Update") { finish(item) }.disabled(grams == nil) }
            }
        }
    }

    private func select(_ id: String?, in servings: [FatSecretServing]) {
        guard let serving = servings.first(where: { $0.servingId == id }) else { return }
        item.fsSelectedServingId = id
        gramsText = NumberFormat.jsString(serving.grams)
        update()
    }

    /// Starts from the original every time, and returns to it, so typing neither adds rounding errors nor loses macros edited by hand.
    private func update() {
        guard let grams else { return }
        let servingId = item.fsSelectedServingId
        item = original
        if grams != original.servingGrams || servingId != original.fsSelectedServingId { item.setAmount(grams: grams, servingId: servingId) }
    }

    private func finish(_ item: CustomMealItem?) {
        onChange(item)
        dismiss()
    }
}

#Preview {
    MealBuilderIngredient(item: CustomMealItem(id: "1", label: "Rice", source: .fdc, sourceId: "1", servingGrams: 150,
                                               macros: Macros(kcal: 195, protein: 4.1, fat: 0.5, carbs: 42))) { _ in }
}
