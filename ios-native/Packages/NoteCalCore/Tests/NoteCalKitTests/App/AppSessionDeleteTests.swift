import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@MainActor @Suite(.stopsSessions) struct AppSessionDeleteTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    private func launchWithTwoUsers() async throws -> AppSession {
        try saveDocument("b", in: fixture.stores.open(userB))
        let session = try await fixture.launch(as: userA)
        var settings = AppSettings()
        settings.preferredUnits = .imperial
        try settings.save(to: fixture.stores.defaults(for: userA))
        for id in [userA, userB] { #expect(session.freeCalls.consume(userId: id)) }
        return session
    }

    @Test func deleteRemovesOnlyThatUsersData() async throws {
        let session = try await launchWithTwoUsers()
        let local = try fixture.photoStore.save(jpeg: Data([1]))
        try fixture.saveWeight("w", photos: [local, "\(userA)/w/1.jpg"], in: #require(session.container))
        try await session.deleteAccount(appleCode: "code")

        #expect(fixture.deletedAppleCode == "code")
        #expect(session.user == nil && session.services?.userID == nil)
        #expect(try fixture.temporary.files() == ["anonymous.store", "\(userB).store"])
        #expect(try AppSettings.load(from: fixture.stores.defaults(for: userA)) == AppSettings())
        #expect(try AppSettings.load(from: fixture.stores.defaults(for: nil)) == AppSettings(), "nothing carries over")
        #expect(session.freeCalls.used(userId: userA) == 0 && session.freeCalls.used(userId: userB) == 1)
        #expect(fixture.photoStore.fileURL(for: local) == nil)
        #expect(await fixture.photos.removed == ["\(userA)/w/1.jpg"])
        #expect(try documents(in: fixture.stores.open(userB)) == ["b"])
        let events = fixture.log.events
        #expect(try #require(events.firstIndex(of: "delete account")) < #require(events.firstIndex(of: "logOut")))
    }

    @Test func failedDeletionChangesNothing() async throws {
        let session = try await launchWithTwoUsers()
        try saveDocument("a", in: #require(session.container))
        fixture.deletionFails = true
        await #expect(throws: AppSessionFixture.DeletionFailed.self) { try await session.deleteAccount() }
        #expect(session.services?.userID == userA)
        #expect(try documents(in: #require(session.container)) == ["a"])
        #expect(try AppSettings.load(from: fixture.stores.defaults(for: userA)).preferredUnits == .imperial)
    }
}
