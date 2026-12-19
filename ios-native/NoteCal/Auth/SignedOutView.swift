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

    var body: some View {
        NavigationStack(path: $path) {
            GetStartedView { path.append(.onboarding) } signIn: { showsSheet = true }
                .navigationDestination(for: Route.self, destination: destination)
        }
        .sheet(isPresented: $showsSheet) {
            SignInSheet {
                showsSheet = false
                path.append(.email)
            }
        }
        .tint(.authAccent)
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
