import NoteCalKit
import SwiftUI

struct WeightTargetStep: View {
    @Binding var data: OnboardingData

    var body: some View {
        let range = data.targetWeightRange, unit = data.weightUnitLabel, months = OnboardingData.timelineMonthRange
        VStack(spacing: 28) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(data.targetWeight)").font(.system(size: 56, weight: .bold)).monospacedDigit()
                Text(unit).font(.title3).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            slider("Weight", value: $data.targetWeight, in: range, valueText: "\(data.targetWeight) \(unit)", showsValue: false) { "\($0) \(unit)" }
            slider("Timeline", value: $data.timelineMonths, in: months,
                   valueText: "\(data.timelineMonths) \(data.timelineMonths == 1 ? "month" : "months")", showsValue: true) { "\($0) mo" }
            if let rate = data.weeklyRate, let weeks = data.timelineWeeks {
                VStack(spacing: 4) {
                    Text("About \(rate)").font(.headline)
                    Text("Reach by \(Self.date(after: weeks))").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            if let warning = data.paceWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.1), in: .rect(cornerRadius: 12))
            }
        }
    }

    private func slider(_ title: String, value: Binding<Int>, in range: ClosedRange<Int>, valueText: String, showsValue: Bool,
                        limit: (Int) -> String) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if showsValue { Text(valueText).font(.headline).monospacedDigit() }
            }
            // A slider over a single value crashes.
            if range.count > 1 {
                Slider(value: Binding { Double(value.wrappedValue) } set: { value.wrappedValue = Int($0.rounded()) },
                       in: Double(range.lowerBound)...Double(range.upperBound), step: 1) { Text(title) }
                    .accessibilityValue(valueText)
                    .sensoryFeedback(.selection, trigger: value.wrappedValue)
            }
            HStack {
                Text(limit(range.lowerBound))
                Spacer()
                Text(limit(range.upperBound))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private static func date(after weeks: Double) -> String {
        Calendar.current.date(byAdding: .day, value: Int(NumberFormat.jsRound(weeks * 7)), to: .now)!
            .formatted(.dateTime.month(.abbreviated).day().year().locale(Locale(identifier: "en_US")))
    }
}

struct MacrosStep: View {
    @Binding var data: OnboardingData

    var body: some View {
        VStack(spacing: 12) {
            card("Protein", $data.proteinPreference, labels: ["Lower", "Standard", "Higher"],
                 descriptions: ["Lower protein (1.2g/kg body weight)", "Balanced protein intake (1.6–2.0g/kg)", "Extra protein for muscle (2.0–2.2g/kg)"])
            card("Carbs", $data.carbPreference, labels: ["Low Carb", "Standard", "High Carb"],
                 descriptions: ["Low carb, higher fat approach", "Balanced macro split", "High carb for fuel, lower fat"])
        }
    }

    /// The texts follow the order of `MacroPreference.allCases`.
    private func card(_ title: String, _ selection: Binding<MacroPreference>, labels: [String], descriptions: [String]) -> some View {
        let options = MacroPreference.allCases
        return VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Picker(title, selection: selection) {
                ForEach(Array(zip(options, labels)), id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: selection.wrappedValue)
            Text(descriptions[options.firstIndex(of: selection.wrappedValue)!]).font(.subheadline).foregroundStyle(.secondary)
        }
        .onboardingCard()
    }
}
