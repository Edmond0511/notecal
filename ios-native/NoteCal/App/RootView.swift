import NoteCalKit
import SwiftData
import SwiftUI

private extension EnvironmentValues {
    /// `modelContainer` does not keep the container alive. A sheet outlives a sign-out while it closes, and its `@Query` crashes without it.
    @Entry var retainedContainer: ModelContainer?
}

struct RootView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var attempt = 0
    @State private var hasLaunched = false
    @State private var launchError: (any Error)?
    @State private var showsImportError = false

    var body: some View {
        content
            .task(id: attempt) { await launch() }
            .onChange(of: scenePhase) { _, phase in
                // `launch` already syncs, so the first activation must not sync again.
                guard phase == .active, hasLaunched else { return }
                Task { await session.foregrounded() }
            }
            .onChange(of: session.importError) { _, error in
                // A missing encryption key is not shown: the app continues as a fresh install.
                showsImportError = error == .unreadableStore
            }
            .alert("Could not import your data", isPresented: $showsImportError) {} message: {
                Text("NoteCal could not read the data from the previous version. It is still on this device, and NoteCal will try again the next time it starts.")
            }
    }

    @ViewBuilder private var content: some View {
        if let services = session.services {
            if services.userID == nil {
                SignedOutView()
            } else {
                SignedInView()
                    .modelContainer(services.container)
                    .environment(\.retainedContainer, services.container)
            }
        } else if let error = launchError ?? session.openError {
            // `openError` also covers a user change that fails after the launch.
            LaunchErrorView(title: "Could not open your data", message: error.localizedDescription) { attempt += 1 }
        } else {
            SplashPlaceholder()
        }
    }

    private func launch() async {
        launchError = nil
        do {
            try await session.launch()
            hasLaunched = true
        } catch {
            launchError = error
        }
    }
}

private struct SignedInView: View {
    @Environment(AppSession.self) private var session
    @Query private var goals: [GoalsRecord]

    var body: some View {
        if !goals.isEmpty {
            HomeView()
        } else if session.firstSyncDone {
            NavigationStack { OnboardingView() }
        } else {
            SplashPlaceholder()
        }
    }
}
