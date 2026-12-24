import Testing
@testable import NoteCalCore

struct BmiScaleTests {
    @Test(arguments: [(5, 0), (15, 0), (20, 0.2), (25, 0.4), (30, 0.6), (40, 1), (60, 1)])
    func placesTheMarker(bmi: Double, expected: Double) {
        #expect(BmiScale.position(bmi) == expected)
    }

    @Test(arguments: [(18.4, BmiScale.Category.underweight), (18.5, .normal), (24.9, .normal), (25, .overweight), (29.9, .overweight), (30, .obese)])
    func picksTheCategory(bmi: Double, expected: BmiScale.Category) {
        #expect(BmiScale.Category(bmi: bmi) == expected)
    }

    @Test func healthyWeightMatchesTheHeight() {
        #expect(BmiScale.healthyWeight(heightCm: 177.8, units: .imperial) == 129...173)
        #expect(BmiScale.healthyWeight(heightCm: 177.8, units: .metric) == 59...78)
    }

    @Test(arguments: [UnitSystem.metric, .imperial])
    func bothEndsOfTheHealthyWeightAreNormal(units: UnitSystem) {
        for heightCm in stride(from: 50.0, through: 275, by: 0.5) {
            let range = BmiScale.healthyWeight(heightCm: heightCm, units: units)
            for weight in [range.lowerBound, range.upperBound] {
                let kg = units == .imperial ? GoalsCalculator.lbsToKg(Double(weight)) : Double(weight)
                #expect(BmiScale.Category(bmi: GoalsCalculator.calculateBMI(weightKg: kg, heightCm: heightCm)) == .normal)
            }
        }
    }
}
