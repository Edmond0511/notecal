import NoteCalKit
import SwiftUI

extension ItemMath.Nutrient {
    var title: String { self == .kcal ? "Calories" : rawValue.capitalized }

    var unit: String {
        switch self {
        case .kcal: "cal"
        case .sodium, .potassium: "mg"
        case .water: "ml"
        default: "g"
        }
    }

    var symbol: String {
        switch self {
        case .kcal: "flame.fill"
        case .protein: "fish.fill"
        case .fat: "drop.fill"
        case .carbs: "leaf.fill"
        case .fiber: "carrot.fill"
        case .sugar: "cube.fill"
        case .sodium: "circle.grid.3x3.fill"
        case .potassium: "bolt.fill"
        case .water: "waterbottle.fill"
        }
    }

    var color: Color {
        switch self {
        case .kcal: .onboardingCalories
        case .protein: .onboardingProtein
        case .fat: .onboardingFat
        case .carbs: .onboardingCarbs
        case .fiber: Color(red: 176 / 255, green: 140 / 255, blue: 90 / 255)
        case .sugar: Color(red: 212 / 255, green: 104 / 255, blue: 126 / 255)
        case .sodium: Color(red: 104 / 255, green: 152 / 255, blue: 190 / 255)
        case .potassium: Color(red: 114 / 255, green: 168 / 255, blue: 104 / 255)
        case .water: Color(red: 123 / 255, green: 163 / 255, blue: 168 / 255)
        }
    }
}

struct EntryDetailNutrientEditor: View {
    @Environment(\.dismiss) private var dismiss
    let nutrient: ItemMath.Nutrient
    let original: Double?
    let onSave: (Double) -> Void
    let onRevert: () -> Void
    private let current: Double
    private let initialText: String
    @State private var text: String

    init(nutrient: ItemMath.Nutrient, current: Double, original: Double?, onSave: @escaping (Double) -> Void, onRevert: @escaping () -> Void) {
        (self.nutrient, self.current, self.original, self.onSave, self.onRevert) = (nutrient, current, original, onSave, onRevert)
        initialText = NumberFormat.jsString(NumberFormat.jsRound(current))
        _text = State(initialValue: initialText)
    }

    var body: some View {
        NavigationStack {
            Form {
                EntryDetailAmountField(label: nutrient.title, text: $text, unit: nutrient.unit)
                Button("Revert", systemImage: "arrow.counterclockwise") {
                    onRevert()
                    dismiss()
                }
                .disabled(original == nil || original == current)
            }
            .navigationTitle("Edit \(nutrient.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(Double(text) == nil) }
            }
        }
        .tint(nutrient.color)
        .presentationDetents([.medium])
    }

    private func save() {
        // The shown value is rounded, so an untouched one keeps its stored value.
        if text != initialText, let value = Double(text) { onSave(value) }
        dismiss()
    }
}

struct EntryDetailAmountField: View {
    let label: String
    @Binding var text: String
    let unit: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            TextField("0", text: $text)
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .keyboardType(.decimalPad)
                .focused($isFocused)
                .accessibilityLabel(label)
                .onChange(of: text) { _, new in text = WeightFormat.cleanInput(new) }
            Text(unit).font(.title3).foregroundStyle(.secondary)
        }
        .onAppear { isFocused = true }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { notification in
            (notification.object as? UITextField)?.selectAll(nil)
        }
    }
}

#Preview {
    EntryDetailNutrientEditor(nutrient: .protein, current: 12.4, original: 10, onSave: { _ in }, onRevert: {})
}
