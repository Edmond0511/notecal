import Foundation
import Testing
@testable import NoteCalCore

private let christmas = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12))!

private func person(_ goal: GoalType = .lose, sex: Sex = .female, age: Int = 25, cm: Double = 170, kg: Double = 70, to target: Double = 65,
                    weeks: Double = 13, activity: ActivityLevel = .moderate, units: UnitSystem = .metric) -> OnboardingData {
    OnboardingData(sex: sex, age: age, heightCm: cm, weightKg: kg, heightUnit: units, weightUnit: units, activity: activity, goal: goal,
                   targetWeightKg: target, timelineWeeks: weeks)
}

private func pounds(_ value: Double) -> Double { GoalsCalculator.lbsToKg(value) }

private func steps(_ data: OnboardingData) -> [GoalStep] {
    data.goalSteps(for: GoalsCalculator.calculateGoals(data.goalsInput!, now: christmas), now: christmas)
}

@Suite struct GoalStepTests {
    private static func path(_ data: OnboardingData) -> GoalPath? {
        data.goalPath(for: GoalsCalculator.calculateGoals(data.goalsInput!, now: christmas), now: christmas)
    }

    @Test func pathLeadsToTheGoalOnTheChosenDay() {
        #expect(Self.path(person()) == GoalPath(start: "70 kg", end: "65 kg", date: person().targetDate(from: christmas), isGain: false))
        #expect(Self.path(person(.gain, to: 75))?.isGain == true)
        #expect(Self.path(person(.maintain)) == GoalPath(start: "70 kg", end: "70 kg", date: nil, isGain: false))
    }

    @Test func pathTakesLongerWhenTheTargetIsRaised() throws {
        let fast = person(age: 40, kg: 60, to: 50, weeks: 8, activity: .light)
        let goals = GoalsCalculator.calculateGoals(fast.goalsInput!, now: christmas)
        #expect(goals.targetKcal < goals.tdee)
        let days = 10 * 7700 / Double(Int(goals.tdee) - Int(goals.targetKcal))
        #expect(days > 8 * 7 + 7)
        let expected = Calendar.current.date(byAdding: .day, value: Int(days.rounded()), to: christmas)!
        let date = try #require(Self.path(fast)?.date)
        #expect(date.hasPrefix(expected.formatted(.dateTime.month(.abbreviated))))
    }

    @Test func losingInKilograms() {
        let steps = steps(person())
        #expect(steps.map(\.title) == ["Burned at rest", "Burned in a day", "423 less than you burn", "65 kg by \(person().targetDate(from: christmas))"])
        #expect(steps.map(\.calories) == [1477, 2289, 1866, 1866])
        #expect(steps.map(\.unit) == ["cal at rest", "cal in a day", "cal to eat", "cal to eat"])
        #expect(steps[0].paragraphs[0].hasPrefix("This is your **BMR**, or basal metabolic rate."))
        #expect(steps[1].paragraphs[1] == "You chose Moderately Active, 3 to 5 workouts a week. For that we multiply your BMR by 1.55, which adds 812.")
        #expect(steps[2].paragraphs == [
            "Eat less than you burn, and your body uses what it has stored. That is how weight goes down.",
            "You want to lose 5 kg in 13 weeks. 1 kg of body weight is about 7700 cal, so 5 kg is 38,500. Over 91 days, that is 423 a day.",
        ])
        let date = Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 26))!
            .formatted(.dateTime.month(.abbreviated).day()).replacing(" ", with: "\u{a0}")
        #expect(steps[3].paragraphs == [
            "423 less a day is 2961 a week. 1 kg of body weight is about 7700 cal, so that is about 0.38 kg a week.",
            "At that pace, the 5 kg you want to lose takes 13 weeks. Counted from today, that is \(date).",
            "Your real weight will go up and down on the way. This is an estimate, with rounded numbers.",
        ])
        #expect(steps[3].course == GoalStep.Course(start: "70 kg", end: "65 kg", date: date, weeks: 13, isGain: false))
    }

    @Test func gaining() {
        let steps = steps(person(.gain, sex: .male, age: 30, cm: 180, kg: 75, to: 80))
        #expect(steps.count == 4)
        #expect(steps[2].title == "423 more than you burn")
        #expect(steps[2].paragraphs[0] == "Eat more than you burn, and your body stores the rest. That is how weight goes up.")
        #expect(steps[3].paragraphs[0].hasPrefix("423 more a day is 2961 a week."))
        #expect(steps[3].course?.isGain == true)
    }

    @Test func holdingSteady() {
        let steps = steps(person(.maintain))
        #expect(steps.count == 3)
        #expect(steps[2].title == "The same as you burn")
        #expect(steps[2].paragraphs == [
            "You want to stay at 70 kg, so there is nothing to add or take away. Your target is your TDEE, what you burn in a day.",
            "This is an estimate, with rounded numbers.",
        ])
        #expect(steps[2].shape == .meter(parts: [1], isOpen: false))
    }

    @Test func raisedToTheMinimum() {
        let small = person(age: 62, cm: 155, kg: 55, to: 50, activity: .sedentary)
        #expect(steps(small).count == 3)
        #expect(steps(small)[2].title == "Raised to our minimum")
        #expect(steps(small)[2].paragraphs == [
            "You want to lose 5 kg in 13 weeks. That takes 423 less a day, which leaves 835.",
            "We never set your target below 1200, so yours is 1200.",
            "That is only 58 less than you burn, so losing 5 kg will take longer than 13 weeks.",
            "This is an estimate, with rounded numbers.",
        ])
        let tiny = person(age: 80, cm: 145, kg: 45, to: 40, activity: .sedentary)
        #expect(steps(tiny)[2].paragraphs[2] == "That is not less than you burn, so it is not a target for losing weight.")
        let fast = person(age: 62, cm: 155, kg: 80, to: 50, weeks: 52.0 / 12, activity: .sedentary)
        #expect(steps(fast)[2].paragraphs[0].hasSuffix("less a day, which is more than you burn."))
        let steady = person(.maintain, age: 80, cm: 145, kg: 40, activity: .sedentary)
        #expect(steps(steady)[2].paragraphs[0].hasPrefix("You want to stay at 40 kg. That takes what you burn, "))
    }

    @Test func pounds() {
        let steps = steps(person(sex: .other, kg: NoteCalCoreTests.pounds(154), to: NoteCalCoreTests.pounds(143), units: .imperial))
        #expect(steps[2].title == "422 less than you burn")
        #expect(steps[2].paragraphs[1] == "You want to lose 11 lbs in 13 weeks. 1 lb of body weight is about 3500 cal. For 11 lbs over 91 days, that is about 422 a day.")
        #expect(steps[3].paragraphs[0] == "422 less a day is 2954 a week. 1 lb of body weight is about 3500 cal, so that is about 0.8 lbs a week.")
        #expect(steps[3].course?.start == "154 lbs" && steps[3].title.hasPrefix("143 lbs by "))
        #expect(!steps.flatMap(\.paragraphs).contains { $0.localizedCaseInsensitiveContains("male") || $0.contains("kg") })
    }

    @Test func oneMonthAndAWeightFromHealth() {
        let month = steps(person(to: 68, weeks: 52.0 / 12))
        #expect(month[2].paragraphs[1] == "You want to lose 2 kg in 1 month. 1 kg of body weight is about 7700 cal, so 2 kg is 15,400. Over 1 month, that is 508 a day.")
        #expect(month[3].paragraphs[1].hasPrefix("At that pace, the 2 kg you want to lose takes 1 month."))
        let health = steps(person(kg: 70.43))
        #expect(health[2].paragraphs[1].hasPrefix("You want to lose 5.4 kg in 13 weeks."))
        #expect(health[3].course?.start == "70.4 kg")
    }

    /// Reads the numbers back out of the finished sentences.
    @Test(arguments: [UnitSystem.metric, .imperial], GoalType.allCases)
    func everySumAddsUp(units: UnitSystem, goal: GoalType) throws {
        for sex in Sex.allCases { for activity in ActivityLevel.allCases { for months in [1, 2, 3, 4, 7, 18] { for weight in [45, 70.43, 98, 160] { for change in [1, 4, 11, 30.0] {
            let isImperial = units == .imperial, kg = isImperial && weight != 70.43 ? NoteCalCoreTests.pounds((weight * 2.2).rounded()) : weight
            let far = isImperial ? NoteCalCoreTests.pounds(change) : change
            let data = person(goal, sex: sex, age: 40, cm: 165, kg: kg, to: goal == .gain ? kg + far : kg - far, weeks: Double(months) * 52 / 12, activity: activity, units: units)
            let goals = GoalsCalculator.calculateGoals(data.goalsInput!, now: christmas), steps = data.goalSteps(for: goals, now: christmas)
            let all = steps.flatMap { [$0.title, $0.unit] + $0.paragraphs }, text = all.joined(separator: "\n")
            let rest = Int(goals.bmr), day = Int(goals.tdee), target = Int(goals.targetKcal)

            #expect(!["nan", "inf", "—", "–", "Optional", "  "].contains(where: text.localizedCaseInsensitiveContains))
            #expect(!text.contains(isImperial ? " kg" : " lb"))
            #expect(all.last!.hasSuffix("This is an estimate, with rounded numbers."))
            #expect(text.components(separatedBy: "This is an estimate").count == 2)
            #expect(steps.map(\.calories) == Array([rest, day, target, target].prefix(steps.count)))

            func numbers(_ pattern: Regex<(Substring, Substring, Substring)>) -> (Int, Int)? {
                text.firstMatch(of: pattern).map { (Int($0.1.filter(\.isNumber))!, Int($0.2.filter(\.isNumber))!) }
            }
            let adds = try #require(text.firstMatch(of: /which adds (\d+)\./))
            #expect(rest + Int(adds.1)! == day)
            if let (daily, weekly) = numbers(/(\d+) (?:less|more) a day is (\d+) a week/) {
                #expect(daily * 7 == weekly && daily == abs(target - day) && steps.count == 4)
                #expect(steps[2].title.hasPrefix("\(daily) "))
            }
            if let (total, daily) = numbers(/is ([\d,]+)\. Over .*, that is (\d+) a day/) {
                #expect(Int((Double(total) / (Double(months) * 52 / 12 * 7)).rounded()) == daily)
            }
            if let (total, days) = numbers(/is ([\d,]+)\. Over (\d+) days/) {
                #expect(Int((Double(total) / Double(days)).rounded()) == abs(target - day))
            }
            if let (daily, left) = numbers(/That takes (\d+) (?:less|more) a day, which (?:leaves|makes) (\d+)/) {
                #expect(day + (goal == .gain ? daily : -daily) == left && left < target && steps.count == 3)
            }
        } } } } }
    }

    @Test func theRingKeepsItsPlaceAndTheBallsStayApart() {
        let ring = DotShape.meter(parts: [1477, 812], isOpen: true).layout()
        #expect(abs(Double(ring.isPale!.count(where: { $0 })) / 900 - 812.0 / 2289) < 0.007)
        #expect(ring.points.allSatisfy { abs(hypot($0.x, $0.y) - DotShape.ringRadius) < DotShape.tubeRadius + 0.01 })
        for count in [1, 4, 13, 26] {
            let points = DotShape.balls(count: count, slope: 1).layout().points
            #expect(points.count == DotShape.count && points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        }
    }
}
