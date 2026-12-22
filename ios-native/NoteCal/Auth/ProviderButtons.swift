import AuthenticationServices
import GoogleSignIn
import NoteCalKit
import SwiftUI

struct ProviderButtons: View {
    var providers: [AuthProvider] = [.apple, .google]
    var showEmail: (() -> Void)?
    @Environment(AppSession.self) private var session
    @State private var signIn = ProviderSignIn()
    @State private var nonce = AppleNonce()
    @State private var emailTaps = 0

    var body: some View {
        VStack(spacing: 12) {
            if providers.contains(.apple) { apple }
            if providers.contains(.google) {
                Button { run(.google, signInWithGoogle) } label: {
                    if signIn.loading == .google {
                        ProgressView()
                    } else {
                        HStack { Image(bundled: "google-g"); Text("Continue with Google") }
                    }
                }
            }
            if let showEmail {
                Button {
                    emailTaps += 1
                    showEmail()
                } label: { Label("Continue with email", systemImage: "envelope") }
            }
            if let error = signIn.error { AuthErrorLabel(message: error) }
        }
        .buttonStyle(AuthButtonStyle())
        .disabled(signIn.loading != nil)
        .sensoryFeedback(.impact(weight: .medium), trigger: signIn.loading) { _, loading in loading != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: emailTaps)
    }

    private var apple: some View {
        SignInWithAppleButton(.continue) { request in
            nonce = AppleNonce()
            request.requestedScopes = [.fullName, .email]
            request.nonce = nonce.sha256
        } onCompletion: { result in
            run(.apple) { try await signInWithApple(result) }
        }
        .frame(height: AuthButtonStyle.height)
        .clipShape(.capsule)
        .opacity(signIn.loading == .apple ? 0.3 : 1)
        .overlay { if signIn.loading == .apple { ProgressView() } }
    }

    private func run(_ provider: AuthProvider, _ work: @escaping @MainActor () async throws -> Void) {
        Task { if await signIn.run(provider, work) { await session.finishSignIn() } }
    }

    private func signInWithApple(_ result: Result<ASAuthorization, any Error>) async throws {
        let authorization: ASAuthorization
        do { authorization = try result.get() } catch ASAuthorizationError.canceled { throw CancellationError() }
        guard let token = (authorization.credential as? ASAuthorizationAppleIDCredential)?.identityToken else {
            throw AuthServiceError.failed(message: "No identity token received from Apple")
        }
        try await session.backend?.authService?.signInWithApple(idToken: String(decoding: token, as: UTF8.self), rawNonce: nonce.raw)
    }

    private func signInWithGoogle() async throws {
        let config = try NoteCalConfig()
        let google = GIDSignIn.sharedInstance
        google.configuration = GIDConfiguration(clientID: config.googleIOSClientID, serverClientID: config.googleWebClientID)
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard let root = windows.first?.rootViewController else {
            throw AuthServiceError.failed(message: "Failed to sign in with Google")
        }
        let nonce = AppleNonce()
        let result: GIDSignInResult
        do { result = try await google.signIn(withPresenting: root, hint: nil, additionalScopes: nil, nonce: nonce.sha256) } catch GIDSignInError.canceled { throw CancellationError() }
        guard let token = result.user.idToken?.tokenString else {
            throw AuthServiceError.failed(message: "No identity token received from Google")
        }
        try await session.backend?.authService?.signInWithGoogle(idToken: token, rawNonce: nonce.raw)
    }
}

extension AppSession {
    func finishSignIn() async {
        // The sign-in itself swaps out the signed-out views, so a `.sensoryFeedback` there would not play.
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard let user = backend?.auth.currentUser else { return }
        // `RootView` shows the failure from `openError`.
        try? await didSignIn(user)
    }
}
