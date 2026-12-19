import NoteCalKit
import SwiftUI

enum EntryDetailEditor: Identifiable {
    case nutrient(ItemMath.Nutrient, FoodItem)
    case quantity(FoodItem), confidence(FoodItem), correction(FoodItem)

    var id: String {
        switch self {
        case .nutrient(let nutrient, let item): "\(nutrient.rawValue) \(item.id)"
        case .quantity(let item): "quantity \(item.id)"
        case .confidence(let item): "confidence \(item.id)"
        case .correction(let item): "correction \(item.id)"
        }
    }
}

/// The rows of one food in `EntryDetailSheet`.
struct EntryDetailItem: View {
    let item: FoodItem
    let micros: [ItemMath.Nutrient]
    let onEdit: (EntryDetailEditor) -> Void
    let onRevert: () -> Void

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                Text(item.label).font(.headline).lineLimit(3)
                Spacer()
                Button { onEdit(.quantity(item)) } label: {
                    HStack(spacing: 4) {
                        Text(ItemMath.quantityText(item)).lineLimit(1)
                        Image(systemName: "pencil").foregroundStyle(.secondary)
                    }
                    .badge(.secondary)
                }
                .accessibilityLabel("Edit Quantity, \(ItemMath.quantityText(item))")
                Button { onEdit(.confidence(item)) } label: {
                    Text(EntryDetailConfidence.text(item.confidence)).badge(EntryDetailConfidence.color(item.confidence))
                }
                .accessibilityLabel("\(EntryDetailConfidence.text(item.confidence)) Confidence")
            }
            .buttonStyle(.plain)
            VStack(spacing: 8) {
                tiles([.kcal, .protein, .fat, .carbs])
                if !micros.isEmpty { tiles(micros) }
            }
            .buttonStyle(.plain)
            if let original = item.originalMacros, original != item.macros {
                Button("Revert to calculated", systemImage: "arrow.counterclockwise", action: onRevert)
            }
            if let reasoning = item.reasoning { EntryDetailReasoning(reasoning: reasoning, source: item.source) }
            Button("Something Off?", systemImage: "exclamationmark.circle") { onEdit(.correction(item)) }
        }
    }

    private func tiles(_ nutrients: [ItemMath.Nutrient]) -> some View {
        HStack(spacing: 8) {
            ForEach(nutrients, id: \.self) { nutrient in
                let value = NumberFormat.jsString(NumberFormat.jsRound(nutrient.value(in: item.macros) ?? 0))
                Button { onEdit(.nutrient(nutrient, item)) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: nutrient.symbol).font(.caption).foregroundStyle(nutrient.color)
                        Text(value + (nutrient == .kcal ? "" : nutrient.unit)).font(.headline).monospacedDigit()
                        Text(nutrient == .kcal ? "cal" : nutrient.rawValue).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(nutrient.color.opacity(0.1), in: .rect(cornerRadius: 12))
                }
                .accessibilityLabel("Edit \(nutrient.title), \(value) \(nutrient.unit)")
            }
        }
    }
}

private extension View {
    func badge(_ color: Color) -> some View {
        font(.caption.weight(.medium))
            .foregroundStyle(color == .secondary ? .primary : color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: .capsule)
    }
}
