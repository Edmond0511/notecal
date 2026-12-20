import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

@MainActor @Suite(.stopsSessions) struct AppSessionAccountDataTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    private func health(_ id: String?) throws -> HealthSettings { try HealthSettings.load(from: fixture.stores.defaults(for: id)) }

    @Test func healthConnectedWhileSignedOutReachesAReturningUser() async throws {
        _ = try fixture.stores.open(userA)
        var own = HealthSettings()
        own.lastHealthPull = healthDate
        try own.save(to: fixture.stores.defaults(for: userA))

        let session = try await fixture.launch()
        var connected = HealthSettings()
        (connected.healthEnabled, connected.pushNutritionEnabled, connected.healthAuthRevoked) = (true, false, true)
        connected.lastHealthPull = .now
        try connected.save(to: #require(session.services).defaults)
        fixture.auth.change(to: AppSessionFixture.user(userA))
        try await session.didSignIn(AppSessionFixture.user(userA))

        let settings = try health(userA)
        #expect(settings.healthEnabled && !settings.pushNutritionEnabled && settings.healthAuthRevoked)
        #expect(await fixture.health.reads.first == healthDate, "weights pulled while signed out were discarded, so they are read again")
    }

    @Test func healthDisconnectedWhileSignedOutStaysOffAndDropsTheQueue() throws {
        _ = try fixture.stores.open(userA)
        try fixture.enableHealth(for: userA)
        let queue = HealthDirtyStore(defaults: fixture.stores.defaults(for: userA))
        try queue.update { $0.writes[.food_entries] = ["e"] }
        try HealthSettings().save(to: fixture.stores.defaults(for: nil))
        _ = try fixture.stores.open(userA)
        #expect(try !health(userA).healthEnabled)
        #expect(try queue.load() == HealthDirtyState())
    }

    @Test func returningUserKeepsTheirHealthSettingsWhenNoneWereSetSignedOut() throws {
        _ = try fixture.stores.open(userA)
        try fixture.enableHealth(for: userA)
        _ = try fixture.stores.open(nil)
        _ = try fixture.stores.open(userA)
        #expect(try health(userA).healthEnabled)
    }

    private func lastUsed(_ id: String) -> Date? { fixture.stores.defaults(for: id).object(forKey: UserStores.lastUsedKey) as? Date }

    @Test func launchPurgesOtherUsersAfterThirtyUnusedDays() async throws {
        _ = try fixture.stores.open(userA)
        try fixture.enableHealth(for: userA)
        fixture.temporary.clock.advance(days: 2)
        try saveDocument("b", in: fixture.stores.open(userB))
        fixture.temporary.clock.advance(days: 29)

        _ = try await fixture.launch()
        #expect(try fixture.temporary.files() == ["anonymous.store", "\(userB).store"])
        #expect(try health(userA) == HealthSettings() && lastUsed(userA) == nil)
        #expect(try documents(in: fixture.stores.open(userB)) == ["b"])
    }

    @Test func launchNeverPurgesTheCurrentUser() async throws {
        try saveDocument("a", in: fixture.stores.open(userA))
        fixture.temporary.clock.advance(days: 100)
        let session = try await fixture.launch(as: userA)
        #expect(try documents(in: #require(session.container)) == ["a"])
        fixture.temporary.clock.advance(days: 100)
        try fixture.stores.purgeUnused(except: userA)
        #expect(try fixture.temporary.files().contains("\(userA).store"))
    }

    @Test func storeWithoutALastUsedTimeStartsCountingAtLaunch() async throws {
        _ = try fixture.stores.open(userB)
        fixture.stores.defaults(for: userB).removeObject(forKey: UserStores.lastUsedKey)
        _ = try await fixture.launch()
        #expect(try fixture.temporary.files().contains("\(userB).store"))
        #expect(lastUsed(userB) == fixture.temporary.clock.now)
    }

    @Test func foregroundAndSignOutCountAsUse() async throws {
        let session = try await fixture.launch(as: userA)
        #expect(lastUsed(userA) == fixture.temporary.clock.now)
        fixture.temporary.clock.advance(days: 20)
        await session.foregrounded()
        #expect(lastUsed(userA) == fixture.temporary.clock.now)
        fixture.temporary.clock.advance(days: 20)
        try await session.signOut()
        #expect(lastUsed(userA) == fixture.temporary.clock.now)
    }
}
