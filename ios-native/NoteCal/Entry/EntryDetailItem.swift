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

/// The card of one food in `EntryDetailSheet`.
struct EntryDetailItem: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: FoodItem
    let micros: [ItemMath.Nutrient]
    /// False shows zeros, so the numbers can roll up.
    let showsValues: Bool
    let onEdit: (EntryDetailEditor) -> Void
    let onRevert: () -> Void

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        VStack(alignment: .leading, spacing: 24) {
            layout {
                Text(item.label).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                pills.fixedSize(horizontal: !isLarge, vertical: true)
            }
            VStack(spacing: 12) {
                nutrients([.kcal, .protein, .fat, .carbs], perRow: isLarge ? 2 : 4)
                nutrients(micros, perRow: isLarge ? 2 : 4)
            }
            if let original = item.originalMacros, original != item.macros {
                Button(action: onRevert) {
                    Label("Revert to calculated", systemImage: "arrow.counterclockwise").font(.subheadline).tapArea(top: 24, bottom: 4)
                }
            }
            if let reasoning = item.reasoning { EntryDetailReasoning(reasoning: reasoning, source: item.source) }
        }
        .buttonStyle(.plain)
        .detailCard()
    }

    private var pills: some View {
        HStack(spacing: 8) {
            Button { onEdit(.quantity(item)) } label: {
                HStack(spacing: 4) {
                    Text(ItemMath.quantityText(item))
                    Image(systemName: "pencil").imageScale(.small).foregroundStyle(.secondary)
                }
                .detailPill()
                .tapArea(top: 12, leading: 4, bottom: 12, trailing: 4)
            }
            .accessibilityLabel("Edit Quantity, \(ItemMath.quantityText(item))")
            Button { onEdit(.confidence(item)) } label: {
                let colors = EntryDetailConfidence.colors(item.confidence)
                Text(EntryDetailConfidence.text(item.confidence))
                    .foregroundStyle(colors.text)
                    .detailPill(colors.tint.opacity(0.18))
                    .tapArea(top: 12, leading: 4, bottom: 12, trailing: 12)
            }
            .accessibilityLabel("\(EntryDetailConfidence.text(item.confidence)) Confidence")
        }
        .minimumScaleFactor(0.6)
    }

    private func nutrients(_ nutrients: [ItemMath.Nutrient], perRow: Int) -> some View {
        ForEach(Array(stride(from: 0, to: nutrients.count, by: perRow)), id: \.self) { start in
            HStack(spacing: 8) {
                ForEach(nutrients[start..<min(start + perRow, nutrients.count)], id: \.self) { tile($0) }
            }
        }
    }

    private func tile(_ nutrient: ItemMath.Nutrient) -> some View {
        let value = nutrient.value(in: item.macros) ?? 0
        return Button { onEdit(.nutrient(nutrient, item)) } label: {
            VStack(spacing: 2) {
                NutrientIcon(nutrient, size: 18)
                Text((showsValues ? value : 0).wholeText + (nutrient == .kcal ? "" : nutrient.unit)).font(.headline).monospacedDigit()
                    .contentTransition(.numericText(value: showsValues ? value : 0))
                    .animation(.easeOut(duration: 0.65), value: showsValues)
                Text(nutrient.title).font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .accessibilityLabel("Edit \(nutrient.title), \(value.wholeText) \(nutrient.unit)")
    }
}
