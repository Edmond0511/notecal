import Foundation
import Testing
@testable import NoteCalCore

private struct PaceCase: Decodable {
    let args: [PaceAdvisor.Input]
    let out: PaceAdvisor.Assessment
}

private func loadPaceCases() throws -> [PaceCase] {
    let url = try #require(Bundle.module.url(forResource: "pace", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode([PaceCase].self, from: Data(contentsOf: url))
}

private func close(_ a: Double, _ b: Double) -> Bool {
    a == b || abs(a - b) <= 1e-9 * max(abs(a), abs(b))
}

@Test func paceAdvisorMatchesRNFixtures() throws {
    let cases = try loadPaceCases()
    #expect(cases.count == 35)
    for c in cases {
        let got = PaceAdvisor.assess(c.args[0])
        let want = c.out
        #expect(got.level == want.level, "\(c.args[0])")
        #expect(got.reasonCode == want.reasonCode, "\(c.args[0])")
        #expect(got.message == want.message, "\(c.args[0])")
        #expect(got.recommendedMinWeeks == want.recommendedMinWeeks, "\(c.args[0])")
        #expect(close(got.weeklyKg, want.weeklyKg), "\(c.args[0])")
        #expect(close(got.weeklyPctBW, want.weeklyPctBW), "\(c.args[0])")
    }
}

@Test func paceAdvisorFlagsKcalFloorEvenAtSafePace() {
    let input = PaceAdvisor.Input(goal: .lose, sex: .female, currentWeightKg: 80, targetWeightKg: 79,
                                  timelineWeeks: 10, tdee: 1500, dailyKcalAdjustment: -400)
    let result = PaceAdvisor.assess(input)
    #expect(result.level == .tooFast)
    #expect(result.reasonCode == .kcalFloor)
    #expect(result.message == "We recommend a longer timeline to keep daily intake sustainable.")
}

@Test func paceAdvisorReturnsSafeZeroesForInvalidInput() {
    let result = PaceAdvisor.assess(.init(goal: .gain, currentWeightKg: 70, targetWeightKg: 75, timelineWeeks: 0))
    #expect(result == .init(level: .safe, weeklyKg: 0, weeklyPctBW: 0, recommendedMinWeeks: 0,
                            message: nil, reasonCode: nil))
}
