import NoteCalKit
import SwiftUI

extension EnvironmentValues {
    /// Onboarding calls this when a signed-out user finishes it. `dismiss` goes back to the first screen.
    @Entry var showSignIn: @MainActor () -> Void = {}
}

struct SignedOutView: View {
    private enum Route { case onboarding, signIn, email, forgotPassword }

    @Environment(AppSession.self) private var session
    @State private var path: [Route] = []
    @State private var showsSheet = false
    @State private var sheetDismissals = 0

    var body: some View {
        NavigationStack(path: $path) {
            GetStartedView { path.append(.onboarding) } signIn: { showsSheet = true }
                .navigationDestination(for: Route.self, destination: destination)
        }
        .sheet(isPresented: Binding { showsSheet } set: { if !$0 { closeSheet() } }) {
            SignInSheet {
                showsSheet = false
                path.append(.email)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: sheetDismissals)
    }

    /// Only a drag or a tap outside gets here. Continue with email has its own haptic.
    private func closeSheet() {
        guard showsSheet else { return }
        sheetDismissals += 1
        showsSheet = false
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .onboarding:
            if let services = session.services {
                OnboardingView()
                    .environment(\.showSignIn) { path.append(.signIn) }
                    // The user's own store adopts these answers at the first sign-in.
                    .modelContainer(services.container)
                    .navigationBarBackButtonHidden()
            }
        case .signIn:
            SignInView { path.append(.email) }
        case .email:
            if let backend = session.backend, let auth = backend.authService {
                EmailSignInView(form: EmailSignInForm(auth: auth) { backend.auth.currentUser != nil }) { path.append(.forgotPassword) }
            }
        case .forgotPassword:
            if let auth = session.backend?.authService { ForgotPasswordView(form: PasswordResetForm(auth: auth)) }
        }
    }
}
