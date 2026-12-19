import Foundation
import Observation

@MainActor public protocol EmailAuthenticating {
    func signIn(email: String, password: String) async throws
    func signUp(email: String, password: String) async throws
    func resetPassword(email: String) async throws
}

extension AuthService: EmailAuthenticating {}

@MainActor @Observable public final class EmailSignInForm {
    public enum Mode: Sendable { case signIn, signUp }

    // SwiftUI writes the same value again when a field loses focus, which must not clear the errors.
    public var mode = Mode.signIn { didSet { if mode != oldValue { (emailError, passwordError, error) = (nil, nil, nil) } } }
    public var email = "" { didSet { if email != oldValue { (emailError, error) = (nil, nil) } } }
    public var password = "" { didSet { if password != oldValue { (passwordError, error) = (nil, nil) } } }
    public private(set) var emailError: String?
    public private(set) var passwordError: String?
    public private(set) var error: String?
    public private(set) var isSubmitting = false
    /// Set when the email belongs to an account of this provider.
    public var redirectProvider: AuthProvider?
    /// Set when the new account must be confirmed by email before the first sign-in.
    public private(set) var confirmationEmail: String?

    @ObservationIgnored private let auth: any EmailAuthenticating
    @ObservationIgnored private let isSignedIn: () -> Bool

    public init(auth: any EmailAuthenticating, isSignedIn: @escaping () -> Bool) {
        (self.auth, self.isSignedIn) = (auth, isSignedIn)
    }

    /// True when the user is signed in.
    public func submit() async -> Bool {
        guard !isSubmitting, validate() else { return false }
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }
        do {
            switch mode {
            case .signIn: try await auth.signIn(email: email, password: password)
            case .signUp: try await auth.signUp(email: email, password: password)
            }
        } catch AuthServiceError.useProvider(let provider) {
            redirectProvider = provider
            return false
        } catch {
            self.error = error.localizedDescription
            return false
        }
        if mode == .signUp, !isSignedIn() {
            confirmationEmail = AuthValidation.normalizeEmail(email)
            return false
        }
        return true
    }

    public func useDifferentEmail() {
        redirectProvider = nil
        (email, password) = ("", "")
    }

    public func finishConfirmation() {
        confirmationEmail = nil
        mode = .signIn
    }

    private func validate() -> Bool {
        let (email, password) = (AuthValidation.validateEmail(email), AuthValidation.validatePassword(password))
        (emailError, passwordError) = (email.message, password.message)
        return email.valid && password.valid
    }
}
