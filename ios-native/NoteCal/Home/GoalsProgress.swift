import NoteCalKit
import SwiftUI

/// The cards of `GoalsPopupView`.
struct GoalsProgress: View {
    struct Amount: Identifiable {
        let nutrient: ItemMath.Nutrient
        let value: Double
        let target: Double

        var id: ItemMath.Nutrient { nutrient }
        var isOver: Bool { value > target }
        var difference: String { NumberFormat.truncateNumber(abs(target - value), maxDigits: 5) }
        var valueText: String { text(value) }
        var targetText: String { text(target) }
        var spokenText: String { "\(nutrient.title), \(valueText) of \(targetText)" }

        private func text(_ amount: Double) -> String {
            switch nutrient {
            case .water: NumberFormat.formatWater(amount).text
            case .kcal: NumberFormat.truncateNumber(amount, maxDigits: 5)
            default: NumberFormat.truncateNumber(amount, maxDigits: 5) + nutrient.unit
            }
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    private let calories: Amount
    private let macros: [Amount]
    private let extras: [Amount]

    init(totals: Macros, goals: UserGoals) {
        let manual = goals.manualTargets
        calories = Amount(nutrient: .kcal, value: totals.kcal, target: manual?.kcal ?? goals.targetKcal)
        macros = [
            Amount(nutrient: .protein, value: totals.protein, target: manual?.protein ?? goals.targetProtein),
            Amount(nutrient: .fat, value: totals.fat, target: manual?.fat ?? goals.targetFat),
            Amount(nutrient: .carbs, value: totals.carbs, target: manual?.carbs ?? goals.targetCarbs),
        ]
        let targets: [(ItemMath.Nutrient, Double?)] = [
            (.fiber, manual?.fiber), (.sugar, manual?.sugar), (.sodium, manual?.sodium), (.potassium, manual?.potassium), (.water, manual?.water),
        ]
        extras = targets.compactMap { nutrient, target in
            target.map { Amount(nutrient: nutrient, value: nutrient.value(in: totals) ?? 0, target: $0) }
        }
    }

    private var isLarge: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 12) {
            calorieCard
            let layout = isLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout { ForEach(macros, content: macroCard) }
            if !extras.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 24, alignment: .leading), count: isLarge ? 1 : 2), spacing: 16) {
                    ForEach(extras, content: extra)
                }
                .detailCard()
            }
        }
        .monospacedDigit()
    }

    private var calorieCard: some View {
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 24))
        return layout {
            ring(calories, size: 112, lineWidth: 12, icon: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(calories.difference).font(.system(size: 44, weight: .bold))
                    Text(calories.isOver ? "cal over" : "cal left").font(.headline).foregroundStyle(calories.isOver ? .red : .secondary)
                }
                Text("\(calories.valueText) of \(calories.targetText) cal").font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .detailCard()
        .accessibilityElement(children: .combine)
    }

    private func macroCard(_ amount: Amount) -> some View {
        VStack(spacing: 2) {
            ring(amount, size: 64, lineWidth: 6, icon: 26).padding(.bottom, 6)
            Text(amount.nutrient.title).font(.headline)
            Text("\(Text(amount.valueText).foregroundStyle(amount.isOver ? .red : .secondary)) / \(amount.targetText)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .accessibilityElement()
        .accessibilityLabel(amount.spokenText)
    }

    private func extra(_ amount: Amount) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                NutrientIcon(amount.nutrient, size: 18)
                Text(amount.nutrient.title).font(.subheadline)
            }
            ProgressLine(fraction: ProgressRing.fraction(amount.value, of: amount.target), color: amount.nutrient.color)
            Text("\(Text(amount.valueText).fontWeight(.semibold).foregroundStyle(amount.isOver ? .red : .primary)) / \(amount.targetText)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        // Without this the grid squeezes the name instead of growing.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement()
        .accessibilityLabel(amount.spokenText)
    }

    private func ring(_ amount: Amount, size: Double, lineWidth: Double, icon: Double) -> some View {
        ProgressRing(value: amount.value, target: amount.target, lineWidth: lineWidth, color: amount.nutrient.color)
            .frame(width: size, height: size)
            // Larger icons would touch the ring.
            .overlay { NutrientIcon(amount.nutrient, size: icon).dynamicTypeSize(.large) }
            .accessibilityHidden(true)
    }
}

private struct ProgressLine: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fraction: Double
    let color: Color
    @State private var shown = 0.0

    var body: some View {
        Capsule()
            .fill(color.opacity(0.2))
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    if shown > 0 { Capsule().fill(color).frame(width: max(proxy.size.height, proxy.size.width * shown)) }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
            .onChange(of: fraction, initial: true) { _, fraction in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.8)) { shown = fraction }
            }
    }
}
