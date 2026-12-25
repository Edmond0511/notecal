import AuthenticationServices
import GoogleSignIn
import NoteCalKit
import SwiftUI

struct ProviderButtons: View {
    var providers: [AuthProvider] = [.apple, .google]
    var showEmail: (() -> Void)?
    @Environment(AppSession.self) private var session
    @Environment(\.authorizationController) private var authorizationController
    @State private var signIn = ProviderSignIn()
    @State private var emailTaps = 0

    var body: some View {
        VStack(spacing: 12) {
            if providers.contains(.apple) {
                Button { run(.apple, signInWithApple) } label: {
                    if signIn.loading == .apple {
                        ProgressView().tint(Color(.systemBackground))
                    } else {
                        label("Continue with Apple") { Image(systemName: "apple.logo") }
                    }
                }
                .buttonStyle(AuthButtonStyle(filled: true))
            }
            if providers.contains(.google) {
                Button { run(.google, signInWithGoogle) } label: {
                    if signIn.loading == .google {
                        ProgressView()
                    } else {
                        label("Continue with Google") { Image(bundled: "google-g").resizable().scaledToFit().frame(height: 20) }
                    }
                }
            }
            if let showEmail {
                Button {
                    emailTaps += 1
                    showEmail()
                } label: {
                    label("Continue with email") { Image(systemName: "envelope").imageScale(.small) }
                }
            }
            if let error = signIn.error { AuthErrorLabel(message: error) }
        }
        .buttonStyle(AuthButtonStyle())
        .disabled(signIn.loading != nil)
        .sensoryFeedback(.impact(weight: .medium), trigger: signIn.loading) { _, loading in loading != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: emailTaps)
    }

    /// Every label is as wide as the longest one, so logos and words line up between buttons.
    private func label(_ title: String, @ViewBuilder logo: () -> some View) -> some View {
        HStack(spacing: 10) {
            logo().frame(width: 26).accessibilityHidden(true)
            ZStack(alignment: .leading) {
                Text("Continue with Google").hidden()
                Text(title)
            }
        }
        // Apple asks for a title of about 43% of the button's height.
        .font(.title2.weight(.medium))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func run(_ provider: AuthProvider, _ work: @escaping @MainActor () async throws -> Void) {
        Task { if await signIn.run(provider, work) { await session.finishSignIn() } }
    }

    private func signInWithApple() async throws {
        let nonce = AppleNonce(), request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = nonce.sha256
        let result: ASAuthorizationResult
        do { result = try await authorizationController.performRequest(request) } catch ASAuthorizationError.canceled { throw CancellationError() }
        guard case .appleID(let credential) = result, let token = credential.identityToken else {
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
