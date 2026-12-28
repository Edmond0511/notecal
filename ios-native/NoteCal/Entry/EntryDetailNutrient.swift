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

    private var canRevert: Bool { original != nil && original != current }

    var body: some View {
        NavigationStack {
            Form {
                EntryDetailAmountField(label: nutrient.title, text: $text, unit: nutrient.unit)
                Button("Revert", systemImage: "arrow.counterclockwise") {
                    onRevert()
                    dismiss()
                }
                .foregroundStyle(canRevert ? Color.accentColor : Color(.tertiaryLabel))
                .disabled(!canRevert)
            }
            .navigationTitle("Edit \(nutrient.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Save", action: save).disabled(Double(text) == nil) }
            }
        }
        .presentationDetents([.medium])
        .popupBackground()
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
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .onAppear { isFocused = true }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { notification in
            (notification.object as? UITextField)?.selectAll(nil)
        }
    }
}

#Preview {
    EntryDetailNutrientEditor(nutrient: .protein, current: 12.4, original: 10, onSave: { _ in }, onRevert: {})
}
