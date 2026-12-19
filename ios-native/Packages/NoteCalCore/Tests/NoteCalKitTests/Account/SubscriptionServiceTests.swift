import Foundation
import Testing
@testable import NoteCalKit

@MainActor private final class FakePurchases: PurchasesClient {
    struct Failure: Error {}
    let (customerUpdates, updates) = AsyncStream<ProCustomer>.makeStream()
    var calls: [String] = []
    var logInResult: ProCustomer?, infoResult: ProCustomer?, restoreResult: ProCustomer?, purchaseResult: ProCustomer?
    var offering: [ProPackage]? = [yearly]
    var offeringFails = false, eligible = true
    var duringLogIn: (() async -> Void)?

    private func reply(_ call: String, _ result: ProCustomer?) throws -> ProCustomer {
        calls.append(call)
        guard let result else { throw Failure() }
        return result
    }
    func configure(apiKey: String) { calls.append("configure") }
    func logIn(userID: String) async throws -> ProCustomer {
        let result = try reply("logIn \(userID)", logInResult)
        await duringLogIn?()
        return result
    }
    func logOut() async throws { calls.append("logOut") }
    func customerInfo(forceFetch: Bool) async throws -> ProCustomer { try reply(forceFetch ? "fetch" : "info", infoResult) }
    func restorePurchases() async throws -> ProCustomer { try reply("restore", restoreResult) }
    func purchase(_ package: ProPackage) async throws -> ProCustomer? { calls.append("purchase"); return purchaseResult }
    func currentOffering() async throws -> [ProPackage]? {
        calls.append("offering")
        if offeringFails { throw Failure() }
        return offering
    }
    func isEligibleForTrial(productID: String) async -> Bool { productID == ProProductID.yearly && eligible }
}

private let yearly = ProPackage(id: "$rc_annual", productID: ProProductID.yearly, price: 39.99, priceString: "$39.99")
private let pro = ProCustomer(pro: ProEntitlement()), free = ProCustomer()

@MainActor struct SubscriptionServiceTests {
    private let client = FakePurchases()

    private func makeService(now: @escaping () -> Date = { Date() }, sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in }) async -> SubscriptionService {
        let service = SubscriptionService(client: client, reconcile: { [client] in await MainActor.run { client.calls.append("reconcile") } }, now: now, sleep: sleep)
        service.configure(apiKey: "key")
        await service.hydration?.value
        client.calls = []
        return service
    }

    private func phase(of service: SubscriptionService) -> PaywallPlans.Phase {
        PaywallPlans(offering: service.offering, offeringError: service.offeringError, trialEligible: nil).phase
    }

    private func eventually(_ condition: () -> Bool) async {
        for _ in 0..<10_000 where !condition() { await Task.yield() }
        #expect(condition())
    }

    @Test func onlyRenewingProductsCountAsAnActiveSubscription() async {
        let service = await makeService()
        client.logInResult = pro
        await service.syncAuth(userID: "a")
        #expect(service.isPro && !service.hasActiveSubscription)
        client.logInResult = ProCustomer(pro: ProEntitlement(), hasActiveSubscription: true)
        await service.syncAuth(userID: "b")
        #expect(service.hasActiveSubscription)
    }

    @Test func syncAuthReconcilesLastAndSkipsRestoreForPro() async {
        let service = await makeService()
        client.logInResult = pro
        await service.syncAuth(userID: "a")
        await eventually { client.calls == ["logIn a", "offering", "reconcile"] }
        #expect(service.isPro && service.offering == [yearly] && service.yearlyTrialEligible == true)
    }

    @Test func syncAuthRestoresThenFallsBackToCustomerInfo() async {
        let service = await makeService()
        (client.logInResult, client.restoreResult) = (free, pro)
        await service.syncAuth(userID: "a")
        await eventually { client.calls == ["logIn a", "restore", "offering", "reconcile"] }
        (client.calls, client.logInResult, client.restoreResult, client.infoResult) = ([], nil, nil, pro)
        await service.syncAuth(userID: "b")
        await eventually { client.calls == ["logIn b", "restore", "info", "offering", "reconcile"] }
    }

    @Test func signedOutNeverRestoresOrReconciles() async {
        let service = await makeService()
        client.infoResult = pro
        await service.syncAuth(userID: nil)
        for _ in 0..<100 { await Task.yield() }
        #expect(client.calls == ["logOut", "info", "offering"])
    }

    @Test func userSwitchDropsTheOlderSync() async {
        let service = await makeService()
        client.logInResult = pro
        client.duringLogIn = { [client] in
            (client.duringLogIn, client.logInResult, client.restoreResult) = (nil, free, free)
            await service.syncAuth(userID: "b")
        }
        await service.syncAuth(userID: "a")
        #expect(client.calls == ["logIn a", "logIn b", "restore", "offering"] && !service.isPro)
    }

    @Test func purchaseAndRestoreReconcileBeforeRefetchingTheOffering() async throws {
        let service = await makeService()
        #expect(try await !service.purchase(yearly))
        #expect(client.calls == ["purchase"])
        (client.calls, client.purchaseResult, client.restoreResult) = ([], pro, free)
        #expect(try await service.purchase(yearly) && service.isPro)
        #expect(client.calls == ["purchase", "reconcile", "offering"])
        client.calls = []
        #expect(try await !service.restore() && !service.isPro)
        #expect(client.calls == ["restore", "offering"])
        (client.calls, client.restoreResult) = ([], pro)
        #expect(try await service.restore())
        #expect(client.calls == ["restore", "reconcile", "offering"])
        client.restoreResult = nil
        await #expect(throws: SubscriptionError.self) { try await service.restore() }
    }

    @Test func becomingProFiresOncePerUser() async {
        let service = await makeService()
        var fired = 0
        service.onProBecameTrue = { fired += 1 }
        (client.logInResult, client.infoResult) = (pro, pro)
        await service.refreshOnForeground()
        await service.syncAuth(userID: "a")
        await service.syncAuth(userID: "a")
        #expect(fired == 1)
        await service.syncAuth(userID: "b")
        #expect(fired == 2)
        client.updates.yield(free)
        await eventually { !service.isPro }
    }

    @Test func expiryEndsProEvenWhenTheFetchFails() async {
        var now = Date(timeIntervalSince1970: 0)
        let (timer, fire) = AsyncStream<Void>.makeStream()
        let service = await makeService(now: { now }, sleep: { #expect($0 == .seconds(65)); for await _ in timer { return } })
        client.purchaseResult = ProCustomer(pro: ProEntitlement(expirationDate: now + 60))
        _ = try? await service.purchase(yearly)
        #expect(service.isPro)
        now += 65
        fire.yield()
        await eventually { !service.isPro }
        #expect(client.calls.filter { $0 == "fetch" }.count == 1)
    }

    @Test func foregroundRetriesAFailedOffering() async {
        client.offeringFails = true
        let service = await makeService()
        #expect(service.offeringError && service.offering == nil && service.yearlyTrialEligible == nil)
        (client.offeringFails, client.eligible) = (false, false)
        await service.refreshOnForeground()
        #expect(!service.offeringError && service.offering == [yearly] && service.yearlyTrialEligible == false)
        client.calls = []
        await service.refreshOnForeground()
        #expect(client.calls == ["info"])
    }

    @Test func noCurrentOfferingIsAnErrorUntilOneLoads() async {
        client.offering = nil
        let service = await makeService()
        #expect(phase(of: service) == .unavailable)
        client.offering = [yearly]
        await service.refreshOffering()
        #expect(phase(of: service) == .ready)
        client.offering = nil
        await service.refreshOffering()
        #expect(phase(of: service) == .ready && service.offering == [yearly])
    }

    @Test func missingKeyLeavesTheClientUntouched() async throws {
        let service = SubscriptionService(client: client, reconcile: {})
        service.configure(apiKey: "")
        #expect(phase(of: service) == .unavailable)
        await service.refreshOffering()
        #expect(phase(of: service) == .unavailable)
        await service.syncAuth(userID: "a")
        #expect(try await !service.restore() && client.calls.isEmpty)
        await #expect(throws: SubscriptionError.notConfigured) { try await service.purchase(yearly) }
    }
}
