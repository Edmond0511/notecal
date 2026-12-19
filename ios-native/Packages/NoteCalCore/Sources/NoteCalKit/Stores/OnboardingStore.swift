import Foundation
import NoteCalCore

@MainActor public struct OnboardingStore {
    private let session: AppSession
    private let services: UserServices
    private let goals: GoalsStore
    private let settings: SettingsStore

    public init?(session: AppSession) {
        guard let services = session.services, let goals = GoalsStore(session: session), let settings = SettingsStore(session: session) else { return nil }
        (self.session, self.services, self.goals, self.settings) = (session, services, goals, settings)
    }

    /// Returns whether the user still has to sign in. Until then the answers are in the signed-out store, which the account adopts.
    public func finish(_ data: OnboardingData) async throws -> Bool {
        let needsSignIn = services.userID == nil
        guard let input = data.goalsInput else { return needsSignIn }
        try await settings.setPreferredUnits(data.heightUnit == .imperial || data.weightUnit == .imperial ? .imperial : .metric)
        if session.subscriptions?.isPro != true {
            var current = try settings.current()
            current.pendingPaywallAfterAuth = true
            try current.save(to: services.defaults)
        }
        // Last: stored goals replace the onboarding with Home, which reads the flag above.
        try await goals.setGoals(GoalsCalculator.calculateGoals(input, now: .now))
        return needsSignIn
    }
}
