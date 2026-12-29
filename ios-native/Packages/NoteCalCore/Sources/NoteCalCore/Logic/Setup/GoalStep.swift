import Foundation

/// One step of "How we got this". Paragraphs are Markdown.
public struct GoalStep: Equatable, Sendable {
    /// The way from today's weight to the target, shown in place of a number.
    public struct Course: Equatable, Sendable {
        public let start: String, end: String, date: String
        public let weeks: Int
        public let isGain: Bool
    }

    public let title: String
    public let paragraphs: [String]
    public let shape: DotShape
    public let calories: Int
    public let unit: String
    public var course: Course?
}

extension OnboardingData {
    /// Empty until every answer is given.
    public func goalSteps(for goals: UserGoals, now: Date) -> [GoalStep] {
        let rest = Int(goals.bmr), day = Int(goals.tdee), target = Int(goals.targetKcal)
        guard let activity, let plan = GoalPlan(data: self, now: now) else { return [] }
        let estimate = "This is an estimate, with rounded numbers."
        // The ring is as long as the larger number, so a target above it leaves a pale end.
        let extra = target > day ? [Double(target - day)] : []
        let top = max(day, target)

        var steps = [
            GoalStep(title: "Burned at rest", paragraphs: [
                "This is your **BMR**, or basal metabolic rate. It is what your body uses in a day just to stay alive: breathing, heartbeat and warmth, even if you lie still.",
                "It comes from your weight, height, age and sex. Every other number here builds on it.",
            ], shape: .meter(parts: [Double(rest), Double(top - rest)], isOpen: true), calories: rest, unit: "cal at rest"),
            GoalStep(title: "Burned in a day", paragraphs: [
                "This is your **TDEE**, or total daily energy expenditure. It is your BMR plus everything you do: moving, working and training.",
                "You chose \(GoalsCalculator.getActivityLevelDescription(activity).title), \(activity.habit). For that we multiply your BMR by \(GoalsCalculator.activityMultipliers[activity]!), which adds \(day - rest).",
                "Eat this much, and your weight stays about the same.",
            ], shape: .meter(parts: [Double(rest), Double(day - rest)] + extra, isOpen: !extra.isEmpty), calories: day, unit: "cal in a day"),
        ]

        let wanted = day + plan.change, isRaised = target > wanted
        let title: String, paragraphs: [String]
        if isRaised {
            title = "Raised to our minimum"
            paragraphs = [plan.wish + (plan.change == 0 ? " That takes what you burn, \(day) a day." : plan.need(leaving: wanted)),
                          "We never set your target below \(target), so yours is \(target).",
                          plan.outcome(target: target, day: day), estimate]
        } else if plan.change == 0 {
            title = "The same as you burn"
            paragraphs = ["You want to stay at \(plan.start), so there is nothing to add or take away. Your target is your TDEE, what you burn in a day.", estimate]
        } else {
            title = "\(abs(plan.change)) \(plan.direction) than you burn"
            paragraphs = [plan.isGain ? "Eat more than you burn, and your body stores the rest. That is how weight goes up."
                : "Eat less than you burn, and your body uses what it has stored. That is how weight goes down.", plan.sum]
        }
        let parts = target == day ? [1] : [Double(min(day, target)), Double(abs(day - target))]
        steps.append(GoalStep(title: title, paragraphs: paragraphs, shape: .meter(parts: parts, isOpen: target < day), calories: target, unit: "cal to eat"))

        if !isRaised, plan.change != 0 {
            let course = GoalStep.Course(start: plan.start, end: plan.end, date: plan.date, weeks: plan.weeks, isGain: plan.isGain)
            steps.append(GoalStep(title: "\(plan.end) by \(plan.date)", paragraphs: [
                plan.pace,
                "At that pace, the \(plan.amount) you want to \(plan.verb) takes \(plan.period). Counted from today, that is \(plan.date).",
                "Your real weight will go up and down on the way. \(estimate)",
            ], shape: .balls(count: min(plan.weeks, 26), slope: plan.isGain ? -1 : 1), calories: target, unit: "cal to eat", course: course))
        }
        return steps
    }

    public func targetDate(from now: Date) -> String { Self.date(days: (timelineWeeks ?? 0) * 7, from: now, showsYear: false) }

    private static func date(days: Double, from now: Date, showsYear: Bool) -> String {
        let date = Calendar.current.date(byAdding: .day, value: Int(NumberFormat.jsRound(days)), to: now)!
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        // Never breaks between the month and the day.
        return date.formatted(showsYear ? style.year() : style).replacing(" ", with: "\u{a0}")
    }
}

/// Where the plan leads, for the results page.
public struct GoalPath: Equatable, Sendable {
    public let start: String, end: String
    /// Nil when the weight stays the same.
    public let date: String?
    public let isGain: Bool
}

extension OnboardingData {
    /// Nil when the daily target does not lead to the goal.
    public func goalPath(for goals: UserGoals, now: Date) -> GoalPath? {
        guard let plan = GoalPlan(data: self, now: now) else { return nil }
        let day = Int(goals.tdee), change = Int(goals.targetKcal) - day
        guard plan.change != 0 else { return change == 0 ? GoalPath(start: plan.start, end: plan.start, date: nil, isGain: false) : nil }
        guard change != 0, (change > 0) == plan.isGain else { return nil }
        // A target raised to our minimum takes longer than the chosen time.
        let days = (timelineWeeks ?? 0) * 7 * Double(plan.change) / Double(change)
        return GoalPath(start: plan.start, end: plan.end, date: Self.date(days: days, from: now, showsYear: days > 360), isGain: plan.isGain)
    }
}

/// The chosen weight and time in words, with the same rounding as `GoalsCalculator`.
private struct GoalPlan {
    let start: String, end: String, amount: String, date: String
    /// Calories a day, negative to lose.
    let change: Int
    let weeks: Int
    let period: String
    let isGain: Bool
    private let isSteady: Bool
    /// "Over 91 days", for a whole number of weeks.
    private let span: String
    private let rate: String
    private let isImperial: Bool
    private let total: Double
    private let isExact: Bool

    init?(data: OnboardingData, now: Date) {
        guard let weightKg = data.weightKg, let goal = data.goal else { return nil }
        (isSteady, isGain, isImperial) = (goal == .maintain, goal == .gain, data.weightUnit == .imperial)
        let isImperial = isImperial, label = data.weightUnitLabel
        // One decimal, because a weight from Apple Health is rarely whole.
        func shown(_ kg: Double) -> Double { NumberFormat.jsRound((isImperial ? GoalsCalculator.kgToLbs(kg) : kg) * 10) / 10 }
        func text(_ value: Double) -> String { "\(value == value.rounded() ? "\(Int(value))" : NumberFormat.toFixed(value, 1)) \(value == 1 && isImperial ? "lb" : label)" }
        start = text(shown(weightKg))
        date = data.targetDate(from: now)
        guard !isSteady else {
            (end, amount, change, weeks, period, span, rate, total, isExact) = (start, "", 0, 0, "", "", "", 0, true)
            return
        }

        guard let targetKg = data.targetWeightKg, let timeline = data.timelineWeeks, timeline > 0, let rate = data.weeklyRate else { return nil }
        let difference = NumberFormat.jsRound(abs(shown(targetKg) - shown(weightKg)) * 10) / 10
        end = text(shown(targetKg))
        amount = text(difference)
        change = Int(GoalsCalculator.calculateGoalAdjustment(currentWeightKg: weightKg, targetWeightKg: targetKg, timelineWeeks: timeline))
        weeks = max(Int(NumberFormat.jsRound(timeline)), 1)
        let months = data.timelineMonths, inWeeks = weeks == 1 ? "1 week" : "\(weeks) weeks"
        var asMonths = data
        asMonths.timelineMonths = months
        // Three months are 13 weeks, but one month is 4.33.
        if abs(timeline - Double(weeks)) < 0.01 {
            period = inWeeks
            span = "\(weeks * 7) days"
        } else if abs(timeline - asMonths.timelineWeeks!) < 0.01 {
            period = months == 1 ? "1 month" : "\(months) months"
            span = period
        } else {
            period = "about \(inWeeks)"
            span = "that time"
        }
        let amountOfRate = rate.replacing("/week", with: "")
        self.rate = Double(amountOfRate.prefix { $0 != " " }) == 0 ? (isImperial ? "under 0.1 lbs" : "under 0.01 kg") : "about \(amountOfRate)"
        total = difference * (isImperial ? 3500 : 7700)
        isExact = Int(NumberFormat.jsRound(total / (timeline * 7))) == abs(change)
    }

    var verb: String { isGain ? "gain" : "lose" }
    var direction: String { isGain ? "more" : "less" }
    var wish: String { isSteady ? "You want to stay at \(start)." : "You want to \(verb) \(amount) in \(period)." }
    private var unitEnergy: String { isImperial ? "1 lb of body weight is about 3500 cal" : "1 kg of body weight is about 7700 cal" }

    /// Shows the total only when dividing it gives the same number as the calculator.
    var sum: String {
        guard isExact else { return "\(wish) \(unitEnergy). For \(amount) over \(span), that is about \(abs(change)) a day." }
        let result = amount.hasPrefix("1 ") ? "" : ", so \(amount) is \(Self.grouped(total))"
        return "\(wish) \(unitEnergy)\(result). Over \(span), that is \(abs(change)) a day."
    }

    var pace: String { "\(abs(change)) \(direction) a day is \(abs(change) * 7) a week. \(unitEnergy), so that is \(rate) a week." }

    func need(leaving wanted: Int) -> String {
        if wanted <= 0 { return " That takes \(-change) less a day, which is more than you burn." }
        return " That takes \(abs(change)) \(direction) a day, which \(isGain ? "makes" : "leaves") \(wanted)."
    }

    func outcome(target: Int, day: Int) -> String {
        let gap = target - day
        if isGain { return "That is \(gap) more than you burn, so gaining \(amount) can take less than \(period)." }
        if isSteady { return "That is \(gap) more than you burn, so your weight can go up slowly." }
        return gap < 0 ? "That is only \(-gap) less than you burn, so losing \(amount) will take longer than \(period)."
            : "That is not less than you burn, so it is not a target for losing weight."
    }

    private static func grouped(_ value: Double) -> String {
        value > 9999 ? value.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "en_US"))) : "\(Int(NumberFormat.jsRound(value)))"
    }
}

private extension ActivityLevel {
    var habit: String {
        switch self {
        case .sedentary: "a desk job and no workouts"
        case .light: "1 to 3 light workouts a week"
        case .moderate: "3 to 5 workouts a week"
        case .active: "6 or more workouts a week, or a physical job"
        case .extra_active: "hard training every day"
        }
    }
}
