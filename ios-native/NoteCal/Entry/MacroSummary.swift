import NoteCalKit
import SwiftUI

/// Calories in a ring split by where they come from, beside the grams of each macro.
struct MacroSummary: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let macros: Macros
    /// Makes the values tappable.
    var onEdit: ((ItemMath.Nutrient) -> Void)?

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 24)) : AnyLayout(HStackLayout(spacing: 24))
        layout {
            editable(.kcal) {
                MacroRing(macros: macros)
                    .overlay {
                        VStack(spacing: 0) {
                            Text(macros.kcal.wholeText).font(.title2.bold()).monospacedDigit().contentTransition(.numericText(value: macros.kcal))
                            Text("cal").font(.caption).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(16)
                    }
                    .frame(width: 112, height: 112)
            }
            VStack(spacing: 0) {
                ForEach(MacroRing.nutrients, id: \.self) { nutrient in
                    let value = nutrient.value(in: macros) ?? 0
                    editable(nutrient) {
                        HStack(spacing: 8) {
                            NutrientIcon(nutrient)
                            Text(nutrient.title)
                            Spacer(minLength: 0)
                            Text(value.wholeText + nutrient.unit).monospacedDigit().foregroundStyle(.secondary).contentTransition(.numericText(value: value))
                        }
                        .frame(minHeight: onEdit == nil ? 36 : 44)
                        .contentShape(.rect)
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.3), value: macros)
    }

    @ViewBuilder private func editable(_ nutrient: ItemMath.Nutrient, @ViewBuilder content: () -> some View) -> some View {
        let label = "\(nutrient.title), \((nutrient.value(in: macros) ?? 0).wholeText) \(nutrient.unit)"
        if let onEdit {
            Button { onEdit(nutrient) } label: { content() }.buttonStyle(.plain).accessibilityLabel("Edit \(label)")
        } else {
            content().accessibilityElement(children: .ignore).accessibilityLabel(label)
        }
    }
}

private struct MacroRing: View {
    static let nutrients: [ItemMath.Nutrient] = [.protein, .carbs, .fat]
    private static let lineWidth = 10.0
    /// Leaves room for the round ends.
    private static let gap = 0.05

    let macros: Macros

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary.opacity(0.5), lineWidth: Self.lineWidth)
            ForEach(arcs, id: \.nutrient) { arc in
                Circle()
                    .trim(from: arc.start, to: arc.end)
                    .stroke(LinearGradient(colors: [arc.nutrient.lightColor, arc.nutrient.color], startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
            }
        }
        .rotationEffect(.degrees(-90))
        .padding(Self.lineWidth / 2)
    }

    private var arcs: [(nutrient: ItemMath.Nutrient, start: Double, end: Double)] {
        let parts = zip(Self.nutrients, [macros.protein * 4, macros.carbs * 4, macros.fat * 9]).filter { $0.1 > 0 }
        let total = parts.reduce(0) { $0 + $1.1 }, gap = parts.count > 1 ? Self.gap : 0
        let available = 1 - gap * Double(parts.count)
        var start = gap / 2
        return parts.map { nutrient, kcal in
            let end = start + max(kcal / total * available, 0.001)
            defer { start = end + gap }
            return (nutrient, start, end)
        }
    }
}

#Preview {
    MacroSummary(macros: Macros(kcal: 122, protein: 8, fat: 4.8, carbs: 11.7)).padding()
}
