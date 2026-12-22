import NoteCalKit
import SwiftUI

struct EmailSignInView: View {
    private enum Field { case email, password }

    @State var form: EmailSignInForm
    let forgotPassword: () -> Void
    @Environment(AppSession.self) private var session
    @FocusState private var focus: Field?
    @State private var showsPassword = false
    @State private var forgotTaps = 0
    @State private var signIns = 0

    private var isSignIn: Bool { form.mode == .signIn }

    var body: some View {
        Form {
            Section {
                Picker("Mode", selection: $form.mode) {
                    Text("Sign in").tag(EmailSignInForm.Mode.signIn)
                    Text("Create account").tag(EmailSignInForm.Mode.signUp)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .sensoryFeedback(.selection, trigger: form.mode)
            } header: {
                Text(isSignIn ? "Sign in to continue tracking." : "Start tracking today.").font(.subheadline).textCase(nil)
            }
            Section {
                EmailField(email: $form.email).focused($focus, equals: .email).submitLabel(.next).onSubmit { focus = .password }
                if let error = form.emailError { FieldError(message: error) }
                passwordField
                if let error = form.passwordError { FieldError(message: error) }
            }
            Section {
                SubmitButton(title: isSignIn ? "Sign in" : "Create account", isLoading: form.isSubmitting, action: submit)
            } footer: {
                VStack(spacing: 20) {
                    if let error = form.error { AuthErrorLabel(message: error) }
                    if isSignIn {
                        Button("Forgot password?") {
                            forgotTaps += 1
                            forgotPassword()
                        }
                        .font(.subheadline)
                    }
                    LegalFooter()
                }
                .padding(.top, 12)
            }
        }
        .readableWidth()
        .background(Color(.systemGroupedBackground))
        .disabled(form.isSubmitting)
        .navigationTitle(isSignIn ? "Welcome back" : "Create account")
        .onAppear { if form.email.isEmpty { focus = .email } }
        .navigationDestination(item: $form.redirectProvider) { provider in
            ProviderRedirectView(provider: provider, useDifferentEmail: form.useDifferentEmail)
        }
        .sheet(isPresented: Binding { form.confirmationEmail != nil } set: { if !$0 { form.finishConfirmation() } }) {
            if let email = form.confirmationEmail { ConfirmEmailView(email: email, done: form.finishConfirmation) }
        }
        .sensoryFeedback(.selection, trigger: forgotTaps)
        .sensoryFeedback(.success, trigger: signIns)
    }

    private var passwordField: some View {
        HStack {
            Group {
                let prompt = isSignIn ? "Password" : "Choose a password"
                if showsPassword { TextField(prompt, text: $form.password) } else { SecureField(prompt, text: $form.password) }
            }
            .textContentType(isSignIn ? .password : .newPassword)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focus, equals: .password)
            .submitLabel(.done)
            .onSubmit(submit)
            Button(showsPassword ? "Hide password" : "Show password", systemImage: showsPassword ? "eye.slash" : "eye") {
                let hadFocus = focus == .password
                showsPassword.toggle()
                // The swap replaces the focused field.
                if hadFocus { Task { focus = .password } }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
    }

    private func submit() {
        Task {
            guard await form.submit() else { return }
            signIns += 1
            await session.finishSignIn()
        }
    }
}

private struct ProviderRedirectView: View {
    let provider: AuthProvider
    let useDifferentEmail: () -> Void

    var body: some View {
        let name = provider.rawValue.capitalized
        VStack(spacing: 20) {
            Text("You already have an account").font(.title.bold())
            Text("This email is registered with \(name). Continue with \(name) to sign in.").foregroundStyle(.secondary)
            ProviderButtons(providers: [provider])
            Button("Use a different email", action: useDifferentEmail).font(.subheadline)
            Spacer()
        }
        .multilineTextAlignment(.center)
        .padding(24)
    }
}

private struct ConfirmEmailView: View {
    let email: String
    let done: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Check your email", systemImage: "envelope.open")
        } description: {
            Text("We sent a confirmation link to \(AuthValidation.maskEmail(email)). Open it to finish creating your account, then sign in.")
        } actions: {
            Button("Back to sign in", action: done).buttonStyle(.glassProminent)
        }
        .presentationDetents([.medium])
    }
}

struct EmailField: View {
    @Binding var email: String

    var body: some View {
        TextField("Email", text: $email)
            .textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }
}

struct FieldError: View {
    let message: String
    var body: some View { Text(message).font(.caption.weight(.medium)).foregroundStyle(.red) }
}

struct SubmitButton: View {
    let title: String
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { if isLoading { ProgressView() } else { Text(title) } }
            .buttonStyle(AuthButtonStyle(filled: true))
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .sensoryFeedback(.impact(weight: .medium), trigger: isLoading) { _, loading in loading }
    }
}
