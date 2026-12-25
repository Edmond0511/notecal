import NoteCalKit
import SwiftUI

struct SetupResults: View {
    let goals: UserGoals
    let data: OnboardingData
    /// Leaves more room for the ring on a small phone.
    let isTight: Bool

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
            arriving(Text(data.outcome).font(.title3.weight(.semibold)).multilineTextAlignment(.center), after: 0)
                .padding(.bottom, isTight ? 4 : 36)
            arriving(row("Protein", goals.targetProtein, .protein), after: 0.12)
            arriving(row("Fat", goals.targetFat, .fat), after: 0.2)
            arriving(row("Carbs", goals.targetCarbs, .carbs), after: 0.28)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 28)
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
