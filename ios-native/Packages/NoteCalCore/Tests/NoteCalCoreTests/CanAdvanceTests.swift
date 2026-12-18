import Foundation
import Testing
@testable import NoteCalCore

private struct CanAdvanceCase: Decodable {
    let step: Int
    let data: OnboardingData
    let out: Bool

    private enum Keys: String, CodingKey { case args, out }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        var args = try container.nestedUnkeyedContainer(forKey: .args)
        step = try args.decode(Int.self)
        data = try args.decode(OnboardingData.self)
        out = try container.decode(Bool.self, forKey: .out)
    }
}

@Test func canAdvanceMatchesRNFixtures() throws {
    let url = try #require(Bundle.module.url(forResource: "canAdvance", withExtension: "json", subdirectory: "Fixtures"))
    let cases = try JSONDecoder().decode([CanAdvanceCase].self, from: Data(contentsOf: url))
    #expect(cases.count == 242)
    for c in cases {
        #expect(Onboarding.canAdvance(step: c.step, data: c.data) == c.out, "step \(c.step): \(c.data)")
    }
}

@Test func canAdvanceRejectsUnknownSteps() {
    let filled = OnboardingData(sex: .male, age: 30, heightCm: 180, weightKg: 80, activity: .light, goal: .maintain)
    #expect(Onboarding.canAdvance(step: 11, data: filled) == false)
    #expect(Onboarding.canAdvance(step: -1, data: filled) == false)
}
