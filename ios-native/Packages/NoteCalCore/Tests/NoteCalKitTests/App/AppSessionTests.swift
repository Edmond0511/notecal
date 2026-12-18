import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@MainActor struct AppSessionTests {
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
}
