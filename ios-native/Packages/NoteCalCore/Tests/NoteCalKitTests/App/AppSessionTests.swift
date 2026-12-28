import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@MainActor @Suite(.stopsSessions) struct AppSessionTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    private func signIn(_ id: String, to session: AppSession) async throws {
        fixture.auth.change(to: AppSessionFixture.user(id))
        try await session.didSignIn(AppSessionFixture.user(id))
    }

    private func documents(_ session: AppSession) throws -> [String] {
        try NoteCalKitTests.documents(in: #require(session.container))
    }

    @Test func launchImportsBeforeCreatingAnyClient() async throws {
        let session = try await fixture.launch(as: userA)
        #expect(Array(fixture.log.events.prefix(3)) == ["import", "backend", "configure purchases"])
        #expect(session.services?.userID == userA && session.user?.id.uuidString.lowercased() == userA)
        #expect(session.firstSyncDone)
        #expect(await fixture.remote.fetches.count == 6)
        try await eventually { fixture.log.events.contains("logIn \(userA)") }
    }

    @Test func importedDataGoesToTheRNUserAndRunsOnce() async throws {
        fixture.importRN = { container, defaults in
            try saveDocument("rn", in: container)
            var state = SyncState()
            (state.lastSignedInUserID, state.dirty.documents) = (userA, ["20260115"])
            try state.save(to: defaults)
            defaults.set(2, forKey: "free-ai-calls:\(userA)")
        }
        let signedOut = try await fixture.launch()
        #expect(try documents(signedOut).isEmpty)
        #expect(signedOut.freeCalls.used(userId: userA) == 2)
        #expect(try fixture.state(userA).dirty.documents == ["20260115"])

        let session = try await fixture.launch(as: userA)
        #expect(try documents(session) == ["rn"])
        #expect(fixture.log.events.filter { $0 == "import" }.count == 1)
    }

    @Test func unreadableRNDataDoesNotBlockTheApp() async throws {
        fixture.importRN = { _, _ in throw MMKVImportError.unreadableStore }
        let session = try await fixture.launch(as: userA)
        #expect(session.importError == .unreadableStore && session.services != nil)
        #expect(!fixture.device.bool(forKey: AppSession.importedKey))
    }

    @Test func lockedKeychainStopsTheLaunchUntilARetry() async throws {
        fixture.importRN = { [log = fixture.log] _, _ in if !log.events.contains("unlock") { throw KeychainError(status: -25308) } }
        let session = fixture.makeSession()
        await #expect(throws: KeychainError.self) { try await session.launch() }
        #expect(session.services == nil && session.backend == nil)
        fixture.log.events.append("unlock")
        try await session.launch()
        #expect(session.services != nil)
    }

    @Test func firstSignInAdoptsAnonymousDataAndPushesIt() async throws {
        let session = try await fixture.launch()
        #expect(session.user == nil && !session.firstSyncDone)
        #expect(await fixture.remote.fetches.isEmpty)
        try saveDocument("onboarding", in: #require(session.container))
        try await signIn(userA, to: session)
        #expect(try documents(session) == ["onboarding"])
        #expect(await fixture.remote.upserts.map(\.table) == [.documents])
    }

    @Test func switchingUsersKeepsDataAndUnsyncedEditsApart() async throws {
        let session = try await fixture.launch(as: userA)
        await fixture.remote.fail(with: URLError(.notConnectedToInternet))
        try saveDocument("a", in: #require(session.container))
        try await session.services?.pusher.markDirty(table: .documents, id: "20260115")
        let pulled = try #require(try fixture.state(userA).lastPull)

        try await signIn(userB, to: session)
        #expect(try documents(session).isEmpty)
        #expect(try fixture.state(userB).dirty == DirtySet())
        #expect(try fixture.state(userA).dirty.documents == ["20260115"])
        #expect(try fixture.state(userA).lastPull == pulled)
        try saveDocument("b", in: #require(session.container))

        await fixture.remote.fail(with: nil)
        try await signIn(userA, to: session)
        #expect(try documents(session) == ["a"])
        #expect(await fixture.remote.upserts.last?.rows.first?["user_id"] == userA)
        #expect(try fixture.state(userA).dirty == DirtySet())
        try await signIn(userB, to: session)
        #expect(try documents(session) == ["b"])
    }

    @Test func signOutKeepsTheStore() async throws {
        let session = try await fixture.launch(as: userA)
        try saveDocument("a", in: #require(session.container))
        fixture.auth.signOutFails = true
        try await session.signOut()
        #expect(session.user == nil && session.services?.userID == nil)
        #expect(try documents(session).isEmpty)
        #expect(fixture.log.events.contains("forget google"))
        try await signIn(userA, to: session)
        #expect(try documents(session) == ["a"])
    }

    @Test func missingStoreIsFetchedAgainInFull() async throws {
        let first = try await fixture.launch(as: userA)
        try await first.signOut()
        var state = SyncState()
        (state.lastPull, state.dirty.documents, state.dirty.user_goals) = (.now, ["20260114"], [SyncPusher.goalsID])
        try state.save(to: fixture.stores.defaults(for: userA))
        for file in try FileManager.default.contentsOfDirectory(at: fixture.temporary.directory, includingPropertiesForKeys: nil)
        where file.lastPathComponent.hasPrefix(userA) { try FileManager.default.removeItem(at: file) }
        let row = DocumentRow(Document(date: "20260115", content: "old", lastModified: healthDate), userID: userA)
        await fixture.remote.serve([row], from: .documents)

        let session = try await fixture.launch(as: userA)
        #expect(await fixture.remote.fetches[.documents] == .some(nil))
        #expect(try documents(session) == ["old"])
        #expect(await fixture.remote.tombstones.isEmpty)
        #expect(await fixture.remote.upserts.isEmpty)
        #expect(try fixture.state(userA).dirty == DirtySet())
    }

    @Test func existingStoreKeepsItsSyncState() async throws {
        _ = try fixture.stores.open(userA)
        var state = SyncState()
        (state.lastPull, state.dirty.documents) = (healthDate, ["20260115"])
        try state.save(to: fixture.stores.defaults(for: userA))
        _ = try fixture.stores.open(userA)
        #expect(try fixture.state(userA) == state)
    }

    @Test func revokedSessionSignsOut() async throws {
        let session = try await fixture.launch(as: userA)
        fixture.auth.change(to: nil)
        try await eventually { session.services != nil && session.services?.userID == nil }
        #expect(session.user == nil)
    }

    @Test func switchCancelsTheQueueAndDropsPro() async throws {
        fixture.proUserID = userA
        let session = try await fixture.launch(as: userA)
        try await eventually { session.subscriptions?.isPro == true }
        let container = try #require(session.container), queue = try #require(session.services?.queue)
        try saveEntry("1", "egg", in: container)
        await session.services?.catchUp()
        #expect(await queue.contains(entryId: "1"))

        try await signIn(userB, to: session)
        #expect(await !queue.contains(entryId: "1"))
        #expect(session.subscriptions?.isPro == false)
        await fixture.resolver.open()
        for _ in 0..<100 { await Task.yield() }
        #expect(try storedEntry("1", in: container).status == .pending)
        #expect(session.subscriptions?.isPro == false)
    }

    @Test func importedHealthWeightsAreSynced() async throws {
        _ = try await fixture.launch(as: userA)
        try fixture.enableHealth(for: userA)
        await fixture.health.setSamples([HealthWeightSample(uuid: "H1", externalUUID: nil, weightKg: 70, date: .now)])
        let session = try await fixture.launch(as: userA)
        #expect(try fixture.state(userA).dirty.weight_entries == ["health-H1"])

        await fixture.health.setSamples([HealthWeightSample(uuid: "H2", externalUUID: nil, weightKg: 71, date: .now)])
        fixture.health.notifyWeightChange()
        try await eventually { try fixture.state(userA).dirty.weight_entries == ["health-H1", "health-H2"] }
        withExtendedLifetime(session) {}
    }

    @Test func remindersFollowTheUser() async throws {
        _ = try await fixture.launch(as: userA)
        var settings = AppSettings()
        settings.notificationsEnabled = true
        try settings.save(to: fixture.stores.defaults(for: userA))
        _ = try await fixture.launch(as: userA)
        try await eventually { fixture.reminders.pending == ["meal-breakfast", "meal-lunch", "meal-dinner"] }
    }
}
