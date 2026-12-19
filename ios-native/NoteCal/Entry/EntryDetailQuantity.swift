import NoteCalKit
import SwiftUI

struct EntryDetailQuantityEditor: View {
    private enum Choice: Equatable {
        case unit(QuantityUnits.QuantityUnit)
        case portion(CommonPortion)
        case serving(FatSecretServing)
    }

    @Environment(\.dismiss) private var dismiss
    let item: FoodItem
    let onSave: (ItemMath.Quantity) -> Void
    @State private var text: String
    @State private var choice: Choice

    init(item: FoodItem, onSave: @escaping (ItemMath.Quantity) -> Void) {
        (self.item, self.onSave) = (item, onSave)
        let unit = ItemMath.gramsPerServing(item) == nil ? .servings : QuantityUnits.normalizeUnit(item.unit) ?? .servings
        _choice = State(initialValue: .unit(unit))
        let isWeighed = unit == .oz || unit == .lbs
        _text = State(initialValue: isWeighed ? QuantityUnits.formatQtyValue(item.qty * (item.servings ?? 1)) : Self.defaultText(unit, item))
    }

    var body: some View {
        NavigationStack {
            Form {
                EntryDetailAmountField(label: "Quantity", text: $text, unit: unitLabel)
                if !portions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack { ForEach(Array(portions.enumerated()), id: \.offset) { portionButton($1) } }
                    }
                }
                // Without a known weight, grams cannot be turned into a share of this food.
                if ItemMath.gramsPerServing(item) != nil { unitPicker }
            }
            .navigationTitle("Edit Quantity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!(Double(text) ?? 0 > 0)) }
            }
        }
        .sensoryFeedback(.selection, trigger: choice)
        .onChange(of: choice) {
            // After the field shows the new amount, so that typing replaces it.
            Task { UIApplication.shared.sendAction(#selector(UIResponder.selectAll), to: nil, from: nil, for: nil) }
        }
        .presentationDetents([.medium, .large])
    }

    private var portions: [Choice] {
        if let servings = item.fsServings, !servings.isEmpty { return servings.map(Choice.serving) }
        return (item.commonPortions ?? []).map(Choice.portion)
    }

    private var unitLabel: String { if case .unit(let unit) = choice { unit.rawValue } else { "×" } }

    private var unitPicker: some View {
        Picker("Unit", selection: Binding<QuantityUnits.QuantityUnit?> {
            if case .unit(let unit) = choice { unit } else { nil }
        } set: { unit in
            guard let unit else { return }
            (choice, text) = (.unit(unit), Self.defaultText(unit, item))
        }) {
            ForEach(QuantityUnits.weightUnits, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private func portionButton(_ portion: Choice) -> some View {
        let isSelected = choice == portion
        let (label, grams): (String, Double?) = switch portion {
        case .portion(let portion): (portion.label, portion.grams)
        case .serving(let serving): (serving.description, serving.metricAmount)
        case .unit(let unit): (unit.rawValue, nil)
        }
        return Button { (choice, text) = (portion, "1") } label: {
            VStack {
                Text(label).font(.subheadline.weight(.medium))
                if let grams { Text("\(NumberFormat.jsString(NumberFormat.jsRound(grams)))g").font(.caption).opacity(0.7) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(isSelected ? Color.white : .primary)
            .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static func defaultText(_ unit: QuantityUnits.QuantityUnit, _ item: FoodItem) -> String {
        switch unit {
        case .servings: QuantityUnits.formatQtyValue(item.servings ?? 1)
        case .g: "100"
        default: "1"
        }
    }

    private func save() {
        guard let amount = Double(text) else { return }
        switch choice {
        case .unit(.servings): onSave(.servings(amount))
        case .unit(let unit): onSave(.weight(amount, unit))
        case .portion(let portion): onSave(.portions(amount, portion))
        case .serving(let serving): onSave(.fatSecret(amount, servingID: serving.servingId))
        }
        dismiss()
    }
}

#Preview {
    EntryDetailQuantityEditor(
        item: FoodItem(id: "1", entryId: "1", label: "Apple", qty: 182, unit: "g", source: .ai, sourceId: "",
                       macros: Macros(kcal: 95, protein: 0.5, fat: 0.3, carbs: 25), confidence: 0.9,
                       commonPortions: [CommonPortion(label: "1 small", grams: 149), CommonPortion(label: "1 large", grams: 223)])) { _ in }
}
