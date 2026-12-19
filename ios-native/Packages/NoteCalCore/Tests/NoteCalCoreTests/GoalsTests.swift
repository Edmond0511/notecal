import Foundation
import Testing
@testable import NoteCalCore

private struct GoalsCase: CustomTestStringConvertible, @unchecked Sendable {
    let fn: String
    let args: [Any]
    let out: Any
    var testDescription: String { "\(fn)(\(args))" }
}

private let goalsCases: [GoalsCase] = {
    let url = Bundle.module.url(forResource: "goals", withExtension: "json", subdirectory: "Fixtures")!
    let raw = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
    return raw.map { GoalsCase(fn: $0["fn"] as! String, args: $0["args"] as! [Any], out: $0["out"]!) }
}()

private func jsonEqual(_ a: Any, _ b: Any) -> Bool {
    if let a = a as? String, let b = b as? String { return a == b }
    if let a = a as? NSNumber, let b = b as? NSNumber {
        let (x, y) = (a.doubleValue, b.doubleValue)
        return x == y || abs(x - y) <= 1e-9 * max(abs(x), abs(y))
    }
    if let a = a as? [String: Any], let b = b as? [String: Any] {
        return Set(a.keys) == Set(b.keys) && a.allSatisfy { jsonEqual($0.value, b[$0.key]!) }
    }
    return false
}

private func evaluate(_ c: GoalsCase) throws -> Any {
    let num = { (i: Int) in (c.args[i] as! NSNumber).doubleValue }
    switch c.fn {
    case "calculateGoals":
        let input = try JSONDecoder().decode(UserGoalsInput.self, from: JSONSerialization.data(withJSONObject: c.args[0]))
        let goals = GoalsCalculator.calculateGoals(input, now: Date(timeIntervalSince1970: 0))
        var out = try JSONSerialization.jsonObject(with: JSONEncoder().encode(goals)) as! [String: Any]
        out["createdAt"] = nil
        out["updatedAt"] = nil
        return out
    case "feetInchesToCm": return GoalsCalculator.feetInchesToCm(feet: num(0), inches: num(1))
    case "cmToFeetInches":
        let r = GoalsCalculator.cmToFeetInches(num(0))
        return ["feet": r.feet, "inches": r.inches]
    case "lbsToKg": return GoalsCalculator.lbsToKg(num(0))
    case "kgToLbs": return GoalsCalculator.kgToLbs(num(0))
    case "calculateBMI": return GoalsCalculator.calculateBMI(weightKg: num(0), heightCm: num(1))
    case "getBMICategory":
        let r = GoalsCalculator.getBMICategory(num(0))
        return ["label": r.label, "color": r.color]
    default: throw CocoaError(.featureUnsupported)
    }
}

@Test(arguments: goalsCases)
private func goalsFixtureMatches(_ c: GoalsCase) throws {
    let actual = try evaluate(c)
    #expect(jsonEqual(actual, c.out), "got \(actual), expected \(c.out)")
}

@Test func goalsFixtureLoadsEveryCase() {
    #expect(goalsCases.count == 87)
}

@Test func goalsRoundingKeepsLargestDoubleBelowHalfAtZero() {
    #expect(NumberFormat.jsRound(0.49999999999999994) == 0)
}

@Test func goalsCalculateGoalsStampsNowAndKeepsTargets() {
    let now = Date(timeIntervalSince1970: 1_768_465_800)
    let input = UserGoalsInput(sex: .female, age: 28, heightCm: 165, weightKg: 70, activityLevel: .moderate,
                               goalType: .lose, proteinPreference: .high, targetWeightKg: 65, timelineWeeks: 10)
    let goals = GoalsCalculator.calculateGoals(input, now: now)
    #expect(goals.createdAt == now && goals.updatedAt == now)
    #expect(goals.proteinPreference == .high && goals.carbPreference == .standard)
    #expect(goals.targetWeightKg == 65 && goals.timelineWeeks == 10)
}

@Test func goalsTargetCaloriesUsesDefaultsWithoutTimelineAndAppliesFloor() {
    #expect(GoalsCalculator.calculateTargetCalories(tdee: 2000, goalType: .gain, sex: .male) == 2300)
    #expect(GoalsCalculator.calculateTargetCalories(tdee: 2000, goalType: .lose, sex: .male, targetWeightKg: 60,
                                                    currentWeightKg: 70, timelineWeeks: 0) == 1500)
    #expect(GoalsCalculator.calculateTargetCalories(tdee: 1400, goalType: .lose, sex: .female) == 1200)
    #expect(GoalsCalculator.calculateGoalAdjustment(currentWeightKg: 80, targetWeightKg: 75, timelineWeeks: 10) == -550)
}

@Test func goalsMacrosCutProteinWhenCarbsStayBelowMinimum() {
    let m = GoalsCalculator.calculateMacros(targetKcal: 1200, goalType: .lose, weightKg: 120)
    #expect(m.fat == 96 && m.carbs == 50 && m.protein == 34)
}

@Test func goalsDescriptionsMatchRNStrings() {
    #expect(GoalsCalculator.getActivityLevelDescription(.light) == ("Light Activity", "Exercise 1-3 days OR standing job"))
    #expect(GoalsCalculator.getActivityLevelDescription(.extra_active) == ("Extra Active", "Physical job + daily exercise"))
    #expect(GoalsCalculator.getGoalTypeDescription(.maintain) == ("Maintain", "Keep current weight", "Weight stable"))
    #expect(GoalsCalculator.getGoalTypeDescription(.gain).title == "Gain Weight")
}

@Test(arguments: [(182.0, 6, 0), (181.0, 5, 11), (152.4, 5, 0), (150.0, 4, 11)])
func feetAndInchesRoundOverTheWholeHeight(cm: Double, feet: Int, inches: Int) {
    let result = GoalsCalculator.cmToFeetInches(cm)
    #expect(result.feet == feet && result.inches == inches)
}
