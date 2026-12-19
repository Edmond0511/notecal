import Foundation
import RevenueCat

public struct ProCustomer: Equatable, Sendable {
    public var pro: ProEntitlement?
    /// Any product that renews. A lifetime purchase does not count.
    public var hasActiveSubscription = false
}

public struct ProPackage: Equatable, Sendable, Identifiable {
    public var id: String
    public var productID: String
    public var price: Double
    public var priceString: String
    public var currencyCode: String?
    public var introOffer: TrialLabel.IntroOffer?
}

@MainActor public protocol PurchasesClient: AnyObject {
    var customerUpdates: AsyncStream<ProCustomer> { get }
    func configure(apiKey: String)
    func logIn(userID: String) async throws -> ProCustomer
    func logOut() async throws
    func customerInfo(forceFetch: Bool) async throws -> ProCustomer
    func restorePurchases() async throws -> ProCustomer
    /// Returns nil when the user cancels.
    func purchase(_ package: ProPackage) async throws -> ProCustomer?
    /// Returns nil when no offering is current.
    func currentOffering() async throws -> [ProPackage]?
    func isEligibleForTrial(productID: String) async -> Bool
}

public final class RevenueCatPurchasesClient: PurchasesClient {
    private var packages: [String: Package] = [:]

    public init() {}

    public var customerUpdates: AsyncStream<ProCustomer> {
        let source = Purchases.shared.customerInfoStream
        return AsyncStream { continuation in
            let task = Task {
                for await info in source { continuation.yield(ProCustomer(info)) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func configure(apiKey: String) {
        Purchases.configure(withAPIKey: apiKey)
    }

    public func logIn(userID: String) async throws -> ProCustomer {
        ProCustomer(try await Purchases.shared.logIn(userID).customerInfo)
    }

    public func logOut() async throws {
        // RevenueCat throws when logging out an anonymous user.
        guard !Purchases.shared.isAnonymous else { return }
        _ = try await Purchases.shared.logOut()
    }

    public func customerInfo(forceFetch: Bool) async throws -> ProCustomer {
        ProCustomer(try await Purchases.shared.customerInfo(fetchPolicy: forceFetch ? .fetchCurrent : .default))
    }

    public func restorePurchases() async throws -> ProCustomer {
        ProCustomer(try await Purchases.shared.restorePurchases())
    }

    public func purchase(_ package: ProPackage) async throws -> ProCustomer? {
        guard let package = packages[package.id] else { throw ErrorCode.productNotAvailableForPurchaseError }
        do {
            let result = try await Purchases.shared.purchase(package: package)
            return result.userCancelled ? nil : ProCustomer(result.customerInfo)
        } catch ErrorCode.purchaseCancelledError {
            return nil
        }
    }

    public func currentOffering() async throws -> [ProPackage]? {
        guard let available = try await Purchases.shared.offerings().current?.availablePackages else { return nil }
        packages = Dictionary(available.map { ($0.identifier, $0) }) { first, _ in first }
        return available.map(ProPackage.init)
    }

    public func isEligibleForTrial(productID: String) async -> Bool {
        await Purchases.shared.checkTrialOrIntroDiscountEligibility(productIdentifiers: [productID])[productID]?.status == .eligible
    }
}

extension ProCustomer {
    fileprivate init(_ info: CustomerInfo) {
        pro = info.entitlements.active[ProRules.entitlementID].map {
            ProEntitlement(expirationDate: $0.expirationDate, isFamilyShared: $0.ownershipType == .familyShared)
        }
        hasActiveSubscription = !info.activeSubscriptions.isEmpty
    }
}

extension ProPackage {
    fileprivate init(_ package: Package) {
        let product = package.storeProduct
        self.init(
            id: package.identifier, productID: product.productIdentifier,
            price: NSDecimalNumber(decimal: product.price).doubleValue, priceString: product.localizedPriceString,
            currencyCode: product.currencyCode, introOffer: product.introductoryDiscount.map(TrialLabel.IntroOffer.init)
        )
    }
}

extension TrialLabel.IntroOffer {
    fileprivate init(_ discount: StoreProductDiscount) {
        let units: [SubscriptionPeriod.Unit: String] = [.day: "DAY", .week: "WEEK", .month: "MONTH", .year: "YEAR"]
        self.init(price: NSDecimalNumber(decimal: discount.price).doubleValue, priceString: discount.localizedPriceString,
                  periodNumberOfUnits: discount.subscriptionPeriod.value, periodUnit: units[discount.subscriptionPeriod.unit] ?? "")
    }
}
