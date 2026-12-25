import NoteCalKit
import SwiftUI

struct SetupResults: View {
    let goals: UserGoals
    /// Leaves more room for the ring on a small phone.
    let isTight: Bool
    let explain: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .onAppear { isShown = true }
    }

    private var content: some View {
        VStack(spacing: 0) {
            arriving(row("Protein", goals.targetProtein, .protein), after: 0)
            arriving(row("Fat", goals.targetFat, .fat), after: 0.08)
            arriving(row("Carbs", goals.targetCarbs, .carbs), after: 0.16)
            arriving(explainButton, after: 0.24).padding(.top, isTight ? 0 : 8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 28)
    }

    private var explainButton: some View {
        Button(action: explain) {
            HStack(spacing: 6) {
                Text("How we got this")
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .font(.body.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func row(_ title: String, _ grams: Double, _ nutrient: ItemMath.Nutrient) -> some View {
        HStack(spacing: 12) {
            NutrientIcon(nutrient, size: 28)
            Text(title).font(.title3.weight(.semibold))
            Spacer()
            Text("\(Int(grams))g").font(.title.bold()).monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(minHeight: isTight ? 44 : 58)
        .accessibilityElement(children: .combine)
    }

    private func arriving(_ content: some View, after delay: Double) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 14)
            .animation(reduceMotion ? .easeInOut(duration: 0.25) : .smooth(duration: 0.55).delay(delay), value: isShown)
    }
}
