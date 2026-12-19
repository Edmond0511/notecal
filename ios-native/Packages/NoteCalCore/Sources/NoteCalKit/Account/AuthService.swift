import CryptoKit
import Foundation
import Observation
import Supabase

public enum AuthServiceError: LocalizedError, Equatable {
    case useProvider(AuthProvider)
    case accountNotFound
    case incorrectCredentials
    case emailAlreadyRegistered
    case failed(message: String)

    public var errorDescription: String? {
        switch self {
        case .useProvider: "You already have an account"
        case .accountNotFound: "No account found. Tap Create account to sign up."
        case .incorrectCredentials: "Email or password is incorrect."
        case .emailAlreadyRegistered: "That email already has an account. Switch to Sign in."
        case .failed(let message): message
        }
    }
}

public struct AppleNonce: Equatable, Sendable {
    public let raw: String
    /// Goes on the Apple or Google request; `raw` goes to Supabase.
    public let sha256: String

    public init(raw: String = UUID().uuidString.lowercased()) {
        self.raw = raw
        sha256 = SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor @Observable public final class AuthService {
    public private(set) var session: Session?
    public private(set) var isLoading = true
    public var user: User? { session?.user }

    @ObservationIgnored private let client: SupabaseClient

    public init(client: SupabaseClient) {
        self.client = client
        Task { [weak self, changes = authStateChanges] in
            for await (event, session) in changes {
                guard let self else { return }
                self.session = session
                isLoading = false
                if event == .initialSession, let session {
                    Task { await self.signOutIfRevoked(session) }
                }
            }
        }
    }

    /// Every access is a new stream that starts with `.initialSession`.
    public nonisolated var authStateChanges: AsyncStream<(event: AuthChangeEvent, session: Session?)> {
        client.auth.authStateChanges
    }

    public func signInWithApple(idToken: String, rawNonce: String) async throws {
        try await signIn(OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: rawNonce))
    }

    /// GoogleSignIn 10 always puts a nonce in the token, so Supabase needs the raw one to accept it.
    public func signInWithGoogle(idToken: String, rawNonce: String) async throws {
        try await signIn(OpenIDConnectCredentials(provider: .google, idToken: idToken, nonce: rawNonce))
    }

    public func signIn(email: String, password: String) async throws {
        do {
            _ = try await client.auth.signIn(email: AuthValidation.normalizeEmail(email), password: password)
        } catch is AuthError {
            // The server rejection is ambiguous: wrong password, OAuth-only account, or no account.
            let result = await precheck(email: email)
            if let provider = result.oauthRedirectProvider { throw AuthServiceError.useProvider(provider) }
            throw result.exists ? AuthServiceError.incorrectCredentials : .accountNotFound
        } catch {
            throw AuthServiceError.failed(message: error.localizedDescription)
        }
    }

    public func signUp(email: String, password: String) async throws {
        let result = await precheck(email: email)
        if let provider = result.oauthRedirectProvider { throw AuthServiceError.useProvider(provider) }
        if result.exists { throw AuthServiceError.emailAlreadyRegistered }
        try await mappingErrors {
            _ = try await client.auth.signUp(
                email: AuthValidation.normalizeEmail(email), password: password,
                data: ["display_name": .string(AuthValidation.deriveDisplayName(email))]
            )
        }
    }

    public func precheck(email: String) async -> PrecheckResult {
        await PrecheckAPI(client: client).precheck(email: email)
    }

    public func resetPassword(email: String) async throws {
        try await mappingErrors {
            try await client.auth.resetPasswordForEmail(
                AuthValidation.normalizeEmail(email), redirectTo: URL(string: "https://notecal.app/auth/reset")
            )
        }
    }

    /// The local session is already gone if this throws; only the server-side revoke failed.
    public func signOut() async throws {
        try await mappingErrors { try await client.auth.signOut(scope: .local) }
    }

    private func signIn(_ credentials: OpenIDConnectCredentials) async throws {
        try await mappingErrors { _ = try await client.auth.signInWithIdToken(credentials: credentials) }
    }

    private func mappingErrors(_ operation: () async throws -> Void) async throws {
        do { try await operation() } catch { throw AuthServiceError.failed(message: error.localizedDescription) }
    }

    private func signOutIfRevoked(_ restored: Session) async {
        do {
            _ = try await client.auth.user()
        } catch AuthError.api(_, _, _, let response) where response.statusCode == 401 {
            guard client.auth.currentSession?.user.id == restored.user.id else { return }
            // Only the revoke of an already revoked token can fail here.
            try? await signOut()
        } catch {
            // Offline or 5xx keeps the cached session; supabase-swift itself clears known revocation codes.
        }
    }
}
