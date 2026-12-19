import Foundation
import Testing
@testable import NoteCalKit

@MainActor private final class FakeEmailAuth: EmailAuthenticating {
    var failure: AuthServiceError?
    var needsConfirmation = false
    var isSignedIn = false
    var calls: [String] = []

    func signIn(email: String, password: String) async throws { try record("signIn", signsIn: true) }
    func signUp(email: String, password: String) async throws { try record("signUp", signsIn: !needsConfirmation) }
    func resetPassword(email: String) async throws { try record("reset", signsIn: false) }

    private func record(_ call: String, signsIn: Bool) throws {
        calls.append(call)
        if let failure { throw failure }
        isSignedIn = signsIn
    }
}

@MainActor struct EmailSignInFormTests {
    private let auth = FakeEmailAuth()

    private func form(_ mode: EmailSignInForm.Mode = .signIn, email: String = "a@b.co", password: String = "password") -> EmailSignInForm {
        let form = EmailSignInForm(auth: auth) { [auth] in auth.isSignedIn }
        form.mode = mode
        (form.email, form.password) = (email, password)
        return form
    }

    @Test func invalidFieldsBlockTheRequestAndClearOnTyping() async {
        let form = form(email: "ab.co", password: "short")
        #expect(await !form.submit() && auth.calls.isEmpty)
        #expect(form.emailError == "Looks like that email is missing an @." && form.passwordError == "At least 8 characters.")
        (form.email, form.password, form.mode) = (form.email, form.password, form.mode)
        #expect(form.emailError != nil && form.passwordError != nil)
        form.email = "a@b.co"
        #expect(form.emailError == nil && form.passwordError != nil)
        form.password = "password"
        #expect(form.passwordError == nil)
    }

    @Test func aModeChangeClearsErrorsAndKeepsTheInput() async {
        auth.failure = .incorrectCredentials
        let form = form()
        #expect(await !form.submit() && form.error == "Email or password is incorrect.")
        form.mode = .signUp
        #expect(form.error == nil && form.email == "a@b.co" && form.password == "password")
    }

    @Test(arguments: [(.signIn, "signIn"), (.signUp, "signUp")] as [(EmailSignInForm.Mode, String)])
    func submitCallsTheServiceForTheMode(mode: EmailSignInForm.Mode, call: String) async {
        let form = form(mode)
        #expect(await form.submit() && auth.calls == [call])
        #expect(!form.isSubmitting && form.error == nil && form.confirmationEmail == nil)
    }

    @Test func signUpWithoutASessionAsksToCheckTheEmail() async {
        auth.needsConfirmation = true
        let form = form(.signUp, email: " a@b.co ")
        #expect(await !form.submit() && form.error == nil)
        #expect(form.confirmationEmail == "a@b.co")
        form.finishConfirmation()
        #expect(form.confirmationEmail == nil && form.mode == .signIn && form.email == " a@b.co ")
    }

    @Test func anOAuthAccountRedirectsToItsProvider() async {
        auth.failure = .useProvider(.google)
        let form = form()
        #expect(await !form.submit() && form.redirectProvider == .google && form.error == nil)
        form.useDifferentEmail()
        #expect(form.redirectProvider == nil && form.email.isEmpty && form.password.isEmpty)
    }
}

@MainActor struct PasswordResetFormTests {
    private let auth = FakeEmailAuth()

    @Test(arguments: [("", "Enter a valid email."), ("ab.co", "Looks like that email is missing an @.")])
    func anInvalidEmailBlocksTheRequest(email: String, message: String) async {
        let form = PasswordResetForm(auth: auth)
        form.email = email
        await form.send()
        #expect(form.emailError == message && auth.calls.isEmpty && !form.isSent)
    }

    @Test func resendWaitsForTheCooldown() async {
        var now = Date(timeIntervalSince1970: 0)
        let form = PasswordResetForm(auth: auth) { now }
        form.email = "a@b.co"
        await form.send()
        #expect(form.isSent && form.cooldown(at: now) == 60)
        now += 59.5
        await form.send()
        #expect(form.cooldown(at: now) == 1 && auth.calls.count == 1)
        now += 0.5
        await form.send()
        #expect(auth.calls.count == 2 && form.cooldown(at: now) == 60)
    }

    @Test func aFailureShowsTheServerMessageAndAllowsARetry() async {
        auth.failure = .failed(message: "Slow down")
        let form = PasswordResetForm(auth: auth)
        form.email = "a@b.co"
        await form.send()
        #expect(form.error == "Slow down" && !form.isSent && form.cooldown(at: .now) == 0)
    }
}

@MainActor struct ProviderSignInTests {
    @Test func reportsFailuresButNotCancellation() async {
        let signIn = ProviderSignIn()
        #expect(await !signIn.run(.google) { throw AuthServiceError.failed(message: "Nope") })
        #expect(signIn.error == "Nope" && signIn.loading == nil)
        #expect(await !signIn.run(.apple) { throw CancellationError() })
        #expect(signIn.error == nil)
        var loading: AuthProvider?
        #expect(await signIn.run(.apple) { loading = signIn.loading } && loading == .apple)
    }

    @Test func ignoresASecondSignInWhileOneRuns() async {
        let signIn = ProviderSignIn()
        var startedSecond = false
        let finishedFirst = await signIn.run(.google) { _ = await signIn.run(.apple) { startedSecond = true } }
        #expect(finishedFirst && !startedSecond)
    }
}
