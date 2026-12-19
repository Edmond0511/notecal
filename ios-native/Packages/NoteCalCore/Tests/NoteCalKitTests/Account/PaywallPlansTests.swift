import Foundation
import Testing
@testable import NoteCalKit

struct PaywallPlansTests {
    private static let trial = TrialLabel.IntroOffer(price: 0, priceString: "$0.00", periodNumberOfUnits: 3, periodUnit: "DAY")
    private let yearly = ProPackage(id: "$rc_annual", productID: ProProductID.yearly, price: 39.99, priceString: "$39.99", currencyCode: "USD", introOffer: trial)
    private let monthly = ProPackage(id: "$rc_monthly", productID: ProProductID.monthly, price: 9.99, priceString: "$9.99", currencyCode: "USD")

    private func plans(_ offering: [ProPackage]?, error: Bool = false, eligible: Bool? = true, locale: String = "en_US") -> PaywallPlans {
        PaywallPlans(offering: offering, offeringError: error, trialEligible: eligible, locale: Locale(identifier: locale))
    }

    @Test func phaseFollowsTheOffering() {
        let unknown = ProPackage(id: "other", productID: "other", price: 79.99, priceString: "$79.99")
        #expect(plans(nil).phase == .loading)
        #expect(plans(nil, error: true).phase == .unavailable)
        #expect(plans([]).phase == .unavailable)
        #expect(plans([unknown]).phase == .unavailable)
        #expect(plans([yearly]).phase == .ready)
        #expect(plans([yearly], error: true).phase == .unavailable)
    }

    @Test func findsPackagesByIdentifierOrProduct() {
        var (customYearly, customMonthly) = (yearly, monthly)
        (customYearly.id, customMonthly.id) = ("a", "b")
        let custom = plans([customMonthly, customYearly])
        #expect(custom.yearly == customYearly && custom.monthly == customMonthly)
        (customYearly.id, customYearly.productID) = ("$rc_annual", "other")
        #expect(plans([customYearly]).yearly == customYearly)
    }

    @Test func eligibleTrialCopy() {
        let plans = plans([yearly, monthly])
        #expect(plans.yearlySubtitle == "3 days free, then $3.33/mo")
        #expect(plans.summary(for: .yearly) == "3 days free, then $39.99/year. Auto-renews. Cancel anytime.")
        #expect(plans.callToAction(for: .yearly) == "Try free for 3 days")
        #expect(plans.showsTrial(for: .yearly) && !plans.showsTrial(for: .monthly))
        #expect(plans.summary(for: .monthly) == "$9.99/month. Auto-renews. Cancel anytime.")
        #expect(plans.callToAction(for: .monthly) == "Continue")
    }

    @Test(arguments: [false, nil] as [Bool?])
    func noTrialPromiseUnlessEligible(eligible: Bool?) {
        let plans = plans([yearly, monthly], eligible: eligible)
        #expect(plans.yearlySubtitle == "$3.33/mo")
        #expect(plans.summary(for: .yearly) == "$39.99/year. Auto-renews. Cancel anytime.")
        #expect(plans.callToAction(for: .yearly) == "Continue" && !plans.showsTrial(for: .yearly))
    }

    @Test func monthlyEquivalentUsesTheLocaleAndFallsBackToThePrice() {
        var package = yearly
        (package.introOffer, package.currencyCode) = (nil, "EUR")
        #expect(plans([package], locale: "de_DE").yearlySubtitle == "3,33\u{a0}€/mo")
        package.currencyCode = nil
        #expect(plans([package]).yearlySubtitle == "$39.99")
        (package.currencyCode, package.price) = ("USD", 0)
        #expect(plans([package]).yearlySubtitle == "$39.99")
    }

    @Test func selectionFallsBackToTheOnlyPlan() {
        #expect(plans([yearly, monthly]).resolve(.monthly) == .monthly)
        #expect(plans([monthly]).resolve(.yearly) == .monthly)
        #expect(plans([yearly]).resolve(.monthly) == .yearly)
        #expect(plans(nil).resolve(.yearly) == .yearly)
        #expect(plans([monthly]).package(for: .monthly) == monthly)
    }
}
