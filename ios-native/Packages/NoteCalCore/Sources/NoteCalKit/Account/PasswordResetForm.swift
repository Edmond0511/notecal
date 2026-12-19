import Foundation
import Observation

@MainActor @Observable public final class PasswordResetForm {
    private static let cooldown: TimeInterval = 60

    public var email = "" { didSet { if email != oldValue { (emailError, error) = (nil, nil) } } }
    public private(set) var emailError: String?
    public private(set) var error: String?
    public private(set) var isSubmitting = false
    public var isSent: Bool { resendDate != nil }

    private var resendDate: Date?
    @ObservationIgnored private let auth: any EmailAuthenticating
    @ObservationIgnored private let now: () -> Date

    public init(auth: any EmailAuthenticating, now: @escaping () -> Date = { .now }) {
        (self.auth, self.now) = (auth, now)
    }

    /// Whole seconds until the email can be sent again.
    public func cooldown(at date: Date) -> Int {
        resendDate.map { max(0, Int($0.timeIntervalSince(date).rounded(.up))) } ?? 0
    }

    public func send() async {
        guard !isSubmitting, cooldown(at: now()) == 0 else { return }
        let result = AuthValidation.validateEmail(email)
        guard result.valid else { return emailError = result.message ?? "Enter a valid email." }
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }
        do {
            try await auth.resetPassword(email: email)
            resendDate = now() + Self.cooldown
        } catch {
            self.error = error.localizedDescription
        }
    }
}
