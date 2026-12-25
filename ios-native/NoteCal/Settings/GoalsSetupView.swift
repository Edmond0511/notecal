import NoteCalKit
import SwiftUI

/// The onboarding questions again, starting from the current goals.
struct GoalsSetupView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var flow: SetupFlow
    @State private var errorMessage: String?
    @State private var saved = false

    init(goals: UserGoals?, units: UnitSystem) {
        let data = goals.map { OnboardingData(goals: $0, units: units) } ?? OnboardingData(heightUnit: units, weightUnit: units)
        _flow = State(initialValue: SetupFlow(data: data, includesHealth: false))
    }

    var body: some View {
        NavigationStack {
            SetupView(flow: $flow, finishTitle: "Save Goals", close: { dismiss() }, finish: save)
        }
        .settingsErrorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: saved)
    }

    private func save() async {
        guard let input = flow.data.goalsInput, let goalsStore = GoalsStore(session: session), let settingsStore = SettingsStore(session: session) else {
            return errorMessage = "Could not save your goals. Please try again."
        }
        do {
            try await goalsStore.setGoals(GoalsCalculator.calculateGoals(input, now: .now))
            try await settingsStore.setPreferredUnits(flow.data.weightUnit)
            saved = true
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
