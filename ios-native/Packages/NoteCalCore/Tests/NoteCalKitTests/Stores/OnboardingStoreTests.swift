import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@MainActor @Suite(.stopsSessions) struct OnboardingStoreTests {
    private let answers = OnboardingData(sex: .female, age: 30, heightCm: 165, weightKg: 60, weightUnit: .imperial, activity: .light, goal: .maintain)

    private func settings(_ session: AppSession) throws -> AppSettings { try #require(try SettingsStore(session: session)?.current()) }
    private func goals(_ session: AppSession) throws -> UserGoals? { try #require(GoalsStore(session: session)).current() }

    @Test func signedOutAnswersReachTheAccountAtSignIn() async throws {
        let fixture = await AppSessionFixture(), session = try await fixture.launch()
        #expect(try await #require(OnboardingStore(session: session)).finish(answers))
        #expect(try goals(session)?.targetKcal == 1815)
        try await session.didSignIn(AppSessionFixture.user(userA))
        #expect(try goals(session)?.input == answers.goalsInput)
        #expect(try settings(session).preferredUnits == .imperial && settings(session).pendingPaywallAfterAuth)
    }

    @Test func signedInWithoutProGetsThePaywallAtHome() async throws {
        let fixture = await AppSessionFixture(), session = try await fixture.launch(as: userA)
        #expect(try await #require(OnboardingStore(session: session)).finish(answers) == false)
        #expect(try goals(session) != nil && settings(session).pendingPaywallAfterAuth)
        #expect(try fixture.state(userA).dirty.user_goals == [SyncPusher.goalsID])
    }

    @Test func proSkipsThePaywall() async throws {
        let fixture = await AppSessionFixture()
        fixture.proUserID = userA
        let session = try await fixture.launch(as: userA)
        while session.subscriptions?.isPro != true { await Task.yield() }
        _ = try await #require(OnboardingStore(session: session)).finish(answers)
        #expect(try goals(session) != nil && !settings(session).pendingPaywallAfterAuth)
    }

    @Test func incompleteAnswersSaveNothing() async throws {
        let session = try await AppSessionFixture().launch(as: userA)
        _ = try await #require(OnboardingStore(session: session)).finish(OnboardingData(sex: .male))
        #expect(try goals(session) == nil && !settings(session).pendingPaywallAfterAuth)
    }
}
