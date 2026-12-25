import NoteCalKit
import SwiftUI

/// The goal setup of the first run. Needs a `NavigationStack` around it.
struct OnboardingView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.showSignIn) private var showSignIn
    @State private var flow = SetupFlow(includesHealth: true)
    @State private var saveFailed = false

    var body: some View {
        SetupView(flow: $flow, finishTitle: "Start tracking", close: nil, finish: finish)
            .toolbar {
                if flow.step == .sex, session.user == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back", systemImage: "chevron.backward") { dismiss() }
                    }
                }
            }
            .onAppear(perform: loadUnits)
            .alert("Could not save your goals", isPresented: $saveFailed) {} message: { Text("Please try again.") }
    }

    private func finish() async {
        do {
            guard let store = OnboardingStore(session: session) else { return saveFailed = true }
            let needsSignIn = try await store.finish(flow.data)
            // Saving the goals replaces this view with Home, so a `.sensoryFeedback` here would not play.
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if needsSignIn { showSignIn() }
        } catch {
            saveFailed = true
        }
    }

    private func loadUnits() {
        guard flow == SetupFlow(includesHealth: true), let units = try? SettingsStore(session: session)?.current().preferredUnits else { return }
        (flow.data.heightUnit, flow.data.weightUnit) = (units, units)
    }
}
