import Foundation
import Testing
@testable import NoteCalCore

// Fixture args are RevenueCat package shapes: [{"product": {"introPrice": ...}}] or [null].
private struct TrialLabelCase: Decodable {
    struct Package: Decodable { let product: Product }
    struct Product: Decodable { let introPrice: TrialLabel.IntroOffer? }
    let args: [Package?]
    let out: String?
}

@Test func trialLabelMatchesRNFixtures() throws {
    let url = try #require(Bundle.module.url(forResource: "trialLabel", withExtension: "json", subdirectory: "Fixtures"))
    let cases = try JSONDecoder().decode([TrialLabelCase].self, from: Data(contentsOf: url))
    #expect(cases.count == 8)
    for c in cases {
        let intro = c.args[0]?.product.introPrice
        #expect(TrialLabel.label(for: intro) == c.out, "\(String(describing: intro))")
    }
}
