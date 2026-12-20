import NoteCalKit
import SwiftUI

struct TargetsStep: View {
    let goals: UserGoals
    let data: OnboardingData

    @State private var explanation: Explanation?
    @State private var showsBreakdown = false

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                HStack {
                    Image(systemName: "flame.fill").font(.title).foregroundStyle(Color.onboardingCalories)
                    Text(text(goals.targetKcal)).font(.system(size: 48, weight: .bold)).monospacedDigit()
                }
                Text("Calories").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .onboardingCard()
            .accessibilityElement(children: .combine)
            HStack(spacing: 12) {
                macro("Protein", goals.targetProtein, "fish.fill", .onboardingProtein)
                macro("Fat", goals.targetFat, "drop.fill", .onboardingFat)
                macro("Carbs", goals.targetCarbs, "leaf.fill", .onboardingCarbs)
            }
            breakdown
            profile
            if let target = goals.targetWeightKg { weightTarget(target) }
        }
        .alert(explanation?.title ?? "", isPresented: Binding { explanation != nil } set: { if !$0 { explanation = nil } }, presenting: explanation) { _ in
        } message: { Text("\($0.description)\n\n\($0.formula)") }
    }

    private func macro(_ title: String, _ grams: Double, _ symbol: String, _ color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color)
            Text("\(text(grams))g").font(.title3.bold()).monospacedDigit().foregroundStyle(color)
            Text(title).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical)
        .background(color.opacity(0.14), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var breakdown: some View {
        DisclosureGroup(isExpanded: $showsBreakdown) {
            VStack(spacing: 12) {
                step("BMR", goals.bmr, "Mifflin-St Jeor · resting metabolic rate", .bmr)
                Divider()
                step("TDEE", goals.tdee, "\(GoalsCalculator.getActivityLevelDescription(goals.activityLevel).title) · daily energy burned", .tdee)
                Divider()
                step("Target", goals.targetKcal, targetCaption, .target)
            }
            .padding(.top, 12)
        } label: {
            Text("How is this calculated?").font(.headline).foregroundStyle(Color.primary)
        }
        .onboardingCard()
        .sensoryFeedback(.impact(weight: .light), trigger: showsBreakdown)
        .sensoryFeedback(.impact(weight: .light), trigger: explanation) { _, new in new != nil }
    }

    private func step(_ title: String, _ value: Double, _ caption: String, _ explanation: Explanation) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Button { self.explanation = explanation } label: {
                    HStack(spacing: 4) {
                        Text(title).foregroundStyle(Color.primary)
                        Image(systemName: "info.circle").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint(explanation.title)
                Spacer()
                Text("\(text(value)) cal").fontWeight(.semibold).monospacedDigit()
                    .foregroundStyle(explanation == .target ? Color.onboardingAccent : .primary)
            }
            Text(caption).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var targetCaption: String {
        let adjustment = goals.targetKcal - goals.tdee, title = GoalsCalculator.getGoalTypeDescription(goals.goalType).title
        if let target = goals.targetWeightKg, let weeks = goals.timelineWeeks, weeks > 0, target != goals.weightKg {
            let kg = abs((target - goals.weightKg) / weeks), isImperial = data.weightUnit == .imperial
            let rate = NumberFormat.toFixed(isImperial ? GoalsCalculator.kgToLbs(kg) : kg, 1)
            return "\(rate) \(isImperial ? "lb" : "kg")/wk → \(adjustment > 0 ? "+" : "−")\(text(abs(adjustment))) cal"
        }
        return adjustment == 0 ? "\(title) · no adjustment" : "\(title) · \(adjustment > 0 ? "surplus" : "deficit")"
    }

    private var profile: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your Profile").font(.headline)
            LabeledContent("Sex", value: goals.sex.rawValue.capitalized)
            LabeledContent("Age", value: "\(text(goals.age)) years")
            LabeledContent("Height", value: height)
            LabeledContent("Weight", value: weight(goals.weightKg))
            LabeledContent("Activity", value: GoalsCalculator.getActivityLevelDescription(goals.activityLevel).title)
            LabeledContent("Goal", value: GoalsCalculator.getGoalTypeDescription(goals.goalType).title)
        }
        .onboardingCard()
    }

    private func weightTarget(_ target: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Weight Target").font(.headline)
            LabeledContent("Current", value: weight(goals.weightKg))
            LabeledContent("Target", value: weight(target))
        }
        .onboardingCard()
    }

    private var height: String {
        guard data.heightUnit == .imperial else { return "\(text(goals.heightCm)) cm" }
        let (feet, inches) = GoalsCalculator.cmToFeetInches(goals.heightCm)
        return "\(feet)'\(inches)\""
    }

    private func weight(_ kg: Double) -> String {
        data.weightUnit == .imperial ? "\(text(GoalsCalculator.kgToLbs(kg))) lbs" : "\(text(kg)) kg"
    }

    private func text(_ value: Double) -> String { NumberFormat.jsString(NumberFormat.jsRound(value)) }
}

private enum Explanation {
    case bmr, tdee, target

    var title: String {
        switch self {
        case .bmr: "BMR (Basal Metabolic Rate)"
        case .tdee: "TDEE (Total Daily Energy Expenditure)"
        case .target: "Daily Calorie Target"
        }
    }

    var description: String {
        switch self {
        case .bmr: "The calories your body burns at complete rest, just to keep vital organs like your heart, lungs, and brain functioning."
        case .tdee: "Your BMR plus calories burned through daily activity and exercise. This is your estimated total daily calorie burn."
        case .target: "The number of calories you should eat each day to reach your goal. Adjusted from your TDEE to create a deficit, surplus, or maintenance balance."
        }
    }

    var formula: String {
        switch self {
        case .bmr: "Calculated using the Mifflin-St Jeor equation based on your sex, age, height, and weight."
        case .tdee: "TDEE = BMR × Activity Multiplier"
        case .target: "Target = TDEE + Goal Adjustment"
        }
    }
}
