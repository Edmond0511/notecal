import NoteCalKit
import SwiftUI

/// What the dots mean on a question step. Scrolls only when the largest text sizes leave too little room.
struct SetupCaption: View {
    let step: SetupStep
    @Binding var data: OnboardingData

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        // Fits the whole pace warning on a small phone.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .age: line("years old")
        case .height: unitMenu($data.heightUnit, imperial: ("ft, in", "Feet and inches"), metric: ("cm", "Centimeters"))
        case .weight: unitMenu($data.weightUnit, imperial: ("lbs", "Pounds"), metric: ("kg", "Kilograms"))
        case .activity: line(data.activityTitle, detail: data.activityDetail)
        case .target: line(data.weightToGo, detail: data.paceText)
        case .sex, .goal, .health, .loading, .results: Color.clear.frame(height: 0)
        }
    }

    private func line(_ title: String, detail: String? = nil) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.title2.bold())
            if let detail { Text(detail).foregroundStyle(.secondary) }
        }
        .monospacedDigit()
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28)
        .accessibilityElement(children: .combine)
        // Lets a drag reach the ruler behind.
        .allowsHitTesting(false)
    }

    private func unitMenu(_ unit: Binding<UnitSystem>, imperial: (short: String, name: String), metric: (short: String, name: String)) -> some View {
        Menu {
            Picker("Unit", selection: unit) {
                Text(imperial.name).tag(UnitSystem.imperial)
                Text(metric.name).tag(UnitSystem.metric)
            }
        } label: {
            HStack(spacing: 4) {
                Text(unit.wrappedValue == .imperial ? imperial.short : metric.short).font(.title2.bold())
                Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(.secondary)
            }
            .frame(minWidth: 88, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Unit")
        .accessibilityValue(unit.wrappedValue == .imperial ? imperial.name : metric.name)
        .sensoryFeedback(.selection, trigger: unit.wrappedValue)
        // Lines the text up with the captions of the other steps.
        .padding(.top, -7)
    }
}
