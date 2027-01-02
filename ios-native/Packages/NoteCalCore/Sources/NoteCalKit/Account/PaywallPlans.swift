import Foundation

/// What the paywall shows for the current offering.
public struct PaywallPlans: Equatable, Sendable {
    public enum Plan: Sendable { case yearly, monthly }
    public enum Phase: Sendable { case loading, unavailable, ready }

    public let phase: Phase
    public let yearly: ProPackage?
    public let monthly: ProPackage?
    private let trialLabel: String?
    private let locale: Locale

    public init(offering: [ProPackage]?, offeringError: Bool, trialEligible: Bool?, locale: Locale = .current) {
        yearly = offering?.first { $0.id == "$rc_annual" || $0.productID.contains("yearly") }
        monthly = offering?.first { $0.id == "$rc_monthly" || $0.productID.contains("monthly") }
        // The offering carries the intro offer even when this Apple ID can no longer use it.
        trialLabel = trialEligible == true ? TrialLabel.label(for: yearly?.introOffer) : nil
        self.locale = locale
        if offeringError || (offering != nil && yearly == nil && monthly == nil) {
            phase = .unavailable
        } else {
            phase = offering == nil ? .loading : .ready
        }
    }

    public var offersTrial: Bool { trialLabel != nil }

    public var yearlyPrice: String { yearly?.priceString ?? "$39.99" }
    public var monthlyPrice: String { monthly?.priceString ?? "$9.99" }

    public var yearlySubtitle: String {
        guard let yearly, yearly.price.isFinite, yearly.price > 0, let code = yearly.currencyCode, !code.isEmpty else { return "Billed yearly" }
        let style = FloatingPointFormatStyle<Double>.Currency(code: code, locale: locale)
        return (yearly.price / 12).formatted(style.rounded(rule: .toNearestOrAwayFromZero)) + " a month"
    }

    public func package(for plan: Plan) -> ProPackage? {
        plan == .yearly ? yearly : monthly
    }

    /// The selected plan, or the other one when only that is on sale.
    public func resolve(_ selection: Plan) -> Plan {
        let other: Plan = selection == .yearly ? .monthly : .yearly
        return package(for: selection) == nil && package(for: other) != nil ? other : selection
    }

    /// App Review guideline 3.1.2(a) requires price, period, renewal and cancellation next to the button.
    public func summary(for plan: Plan) -> String {
        guard plan == .yearly else { return "Renews at \(monthlyPrice)/month until canceled" }
        return (trialLabel.map { "\($0), then renews" } ?? "Renews") + " at \(yearlyPrice)/year until canceled"
    }

    public func callToAction(for plan: Plan) -> String {
        guard plan == .yearly, let trialLabel else { return "Continue" }
        return "Try Free for \(trialLabel.replacingOccurrences(of: " free", with: "").capitalized)"
    }
}
