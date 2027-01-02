import Foundation
import Observation
import os

public enum SubscriptionError: Error, Equatable {
    case notConfigured
    case store(message: String)
}

@MainActor @Observable public final class SubscriptionService {
    public private(set) var isPro = false
    public private(set) var offering: [ProPackage]?
    /// Also true when there is no key or no current offering to show.
    public private(set) var offeringError = false
    /// Nil means unknown: do not promise a trial.
    public private(set) var yearlyTrialEligible: Bool?
    /// Not observable: read it when the user acts.
    public var hasActiveSubscription: Bool { customer?.hasActiveSubscription ?? false }
    /// False until the store has answered for the signed-in user.
    var isKnownFree: Bool { hasLoggedIn && !isPro }
    @ObservationIgnored public var onProBecameTrue: (@MainActor () -> Void)?

    @ObservationIgnored private(set) var hydration: Task<Void, Never>?
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var expiryRefresh: Task<Void, any Error>?
    @ObservationIgnored private var customer: ProCustomer?
    @ObservationIgnored private var fetchedExpiration: Date?
    @ObservationIgnored private var isConfigured = false
    @ObservationIgnored private var hasSynced = false
    @ObservationIgnored private var hasLoggedIn = false
    @ObservationIgnored private var userID: String?
    // Bumped on every user change so results requested for a previous user are dropped.
    @ObservationIgnored private var identity = 0
    @ObservationIgnored private var offeringRequest = 0

    private let client: any PurchasesClient
    private let reconcile: @Sendable () async -> Void
    private let now: () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let logger = Logger(subsystem: "NoteCal", category: "Subscriptions")

    public init(
        client: any PurchasesClient = RevenueCatPurchasesClient(),
        reconcile: @escaping @Sendable () async -> Void,
        now: @escaping () -> Date = { Date() },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        (self.client, self.reconcile, self.now, self.sleep) = (client, reconcile, now, sleep)
    }

    /// Call before `syncAuth`.
    public func configure(apiKey: String) {
        guard !isConfigured else { return }
        guard !apiKey.isEmpty else {
            logger.error("RevenueCat key missing, the paywall will not load")
            offeringError = true
            return
        }
        client.configure(apiKey: apiKey)
        isConfigured = true
        updates = Task { [weak self, stream = client.customerUpdates] in
            for await customer in stream { self?.apply(customer) }
        }
        hydration = Task {
            async let customer: Void = refresh()
            async let offering: Void = refreshOffering()
            _ = await (customer, offering)
        }
    }

    /// Call once the persisted session resolves, then on every user id change.
    public func syncAuth(userID: String?) async {
        if !hasSynced || userID != self.userID {
            identity += 1
            if hasSynced {
                apply(nil)
                yearlyTrialEligible = nil
            }
            (hasSynced, hasLoggedIn, self.userID) = (true, false, userID)
        }
        guard isConfigured else { return }
        let identity = identity

        var customer: ProCustomer?, loggedIn = false
        if let userID {
            customer = await attempt("logIn") { try await client.logIn(userID: userID) }
            guard identity == self.identity else { return }
            loggedIn = customer != nil
            // logIn can return server state that lags the StoreKit receipt, so re-validate before showing a paywall.
            if !grantsPro(customer) {
                customer = await attempt("restore") { try await client.restorePurchases() } ?? customer
            }
        } else {
            await attempt("logOut") { try await client.logOut() }
        }
        guard identity == self.identity else { return }
        if customer == nil {
            customer = await attempt("customerInfo") { try await client.customerInfo(forceFetch: false) }
            guard identity == self.identity else { return }
        }
        if let customer { apply(customer) }
        hasLoggedIn = loggedIn

        await refreshOffering()
        guard identity == self.identity, userID != nil, grantsPro(customer) else { return }
        Task { [reconcile] in await reconcile() }
    }

    /// Returns false when the user cancels or the purchase does not grant Pro.
    public func purchase(_ package: ProPackage) async throws(SubscriptionError) -> Bool {
        guard isConfigured else { throw .notConfigured }
        return try await complete { try await client.purchase(package) }
    }

    public func restore() async throws(SubscriptionError) -> Bool {
        guard isConfigured else { return false }
        return try await complete { try await client.restorePurchases() }
    }

    public func refreshOnForeground() async {
        fetchedExpiration = nil
        await refresh()
        if offeringError, offering == nil { await refreshOffering() }
    }

    public func refreshOffering() async {
        guard isConfigured else { return }
        offeringRequest += 1
        let request = offeringRequest
        do {
            let latest = try await client.currentOffering()
            guard request == offeringRequest else { return }
            if let latest { offering = latest }
            offeringError = offering == nil
            guard latest != nil else { return }
        } catch {
            guard request == offeringRequest else { return }
            logger.error("offerings failed: \(error)")
            offeringError = true
            return
        }
        yearlyTrialEligible = nil
        let eligible = await client.isEligibleForTrial(productID: ProProductID.yearly)
        if request == offeringRequest { yearlyTrialEligible = eligible }
    }

    private func refresh(forceFetch: Bool = false) async {
        guard isConfigured else { return }
        let identity = identity
        let latest = await attempt("customerInfo") { try await client.customerInfo(forceFetch: forceFetch) }
        guard identity == self.identity else { return }
        // On failure, re-apply the known customer so a passed expiry still ends Pro offline.
        apply(latest ?? customer)
    }

    private func complete(_ transaction: () async throws -> ProCustomer?) async throws(SubscriptionError) -> Bool {
        let identity = identity
        let result: ProCustomer?
        do {
            result = try await transaction()
        } catch {
            throw .store(message: error.localizedDescription)
        }
        guard let result, identity == self.identity else { return false }
        apply(result)
        // The webhook can lag, and until the server has the row every AI call returns 403.
        if grantsPro(result) { await reconcile() }
        await refreshOffering()
        return grantsPro(result)
    }

    private func apply(_ customer: ProCustomer?) {
        self.customer = customer
        let wasPro = isPro
        isPro = grantsPro(customer)
        scheduleExpiryRefresh()
        if isPro, !wasPro { onProBecameTrue?() }
    }

    private func scheduleExpiryRefresh() {
        expiryRefresh?.cancel()
        // One fetch per expiration, otherwise a stale cached entitlement would refetch in a loop.
        guard let expiration = customer?.pro?.expirationDate, expiration != fetchedExpiration else { return }
        let delay: TimeInterval
        switch ProRules.refreshSchedule(expiration: expiration, now: now()) {
        case .skip: return
        case .now: delay = 0
        case .later(let seconds): delay = seconds
        }
        expiryRefresh = Task { [weak self, sleep] in
            try await sleep(.seconds(delay))
            try Task.checkCancellation()
            self?.fetchedExpiration = expiration
            await self?.refresh(forceFetch: true)
        }
    }

    private func grantsPro(_ customer: ProCustomer?) -> Bool {
        ProRules.isPro(entitlement: customer?.pro, now: now())
    }

    @discardableResult
    private func attempt<T: Sendable>(_ operation: String, _ body: () async throws -> T) async -> T? {
        do {
            return try await body()
        } catch {
            logger.error("\(operation) failed: \(error)")
            return nil
        }
    }
}
