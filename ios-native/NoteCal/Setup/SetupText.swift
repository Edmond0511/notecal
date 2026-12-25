import Foundation
import NoteCalKit

extension OnboardingData {
    var activityTitle: String { GoalsCalculator.getActivityLevelDescription(activity ?? .moderate).title }

    var activityDetail: String {
        let week = switch activity ?? .moderate {
        case .sedentary: "A desk job, no workouts"
        case .light: "1 to 3 light workouts a week"
        case .moderate: "3 to 5 workouts a week"
        case .active: "6 or more, or a physical job"
        case .extra_active: "Hard training every day"
        }
        guard let sex, let age, let heightCm, let weightKg, let activity else { return "\(week)." }
        let bmr = GoalsCalculator.calculateBMR(sex: sex, weightKg: weightKg, heightCm: heightCm, age: Double(age))
        return "\(week). \(Int(GoalsCalculator.calculateTDEE(bmr: bmr, activityLevel: activity))) cal a day."
    }

    var weightToGo: String {
        let amount = abs(targetWeight - rulerValue(for: .weight))
        let unit = amount == 1 && weightUnit == .imperial ? "lb" : weightUnitLabel
        return "\(amount) \(unit) to \(goal == .gain ? "gain" : "lose")"
    }

    var paceText: String? {
        if let paceWarning { return paceWarning }
        let rate = weeklyRate?.replacing("/week", with: " a week")
        return rate == "0.0 lbs a week" ? "Under 0.1 lbs a week" : rate
    }

    var targetDate: String {
        let days = Int(NumberFormat.jsRound((timelineWeeks ?? 0) * 7))
        return Calendar.current.date(byAdding: .day, value: days, to: .now)!.formatted(.dateTime.month(.abbreviated).day())
    }

    var outcome: String {
        goal == .maintain ? "Holding steady at \(rulerValue(for: .weight)) \(weightUnitLabel)" : "\(targetWeight) \(weightUnitLabel) by \(targetDate)"
    }

    func spokenValue(for step: SetupStep) -> String {
        let value = rulerValue(for: step)
        return switch step {
        case .age: "\(value) years old"
        case .height: heightUnit == .imperial ? "\(value / 12) feet \(value % 12) inches" : "\(value) centimeters"
        case .activity: activityTitle
        default: "\(value) \(weightUnit == .imperial ? "pounds" : "kilograms")"
        }
    }
}
