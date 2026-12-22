import NoteCalKit
import SwiftUI

struct ForgotPasswordView: View {
    @State var form: PasswordResetForm
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool
    @State private var backTaps = 0

    var body: some View {
        Group { if form.isSent { sent } else { request } }
            .sensoryFeedback(.success, trigger: form.isSent) { _, isSent in isSent }
            .sensoryFeedback(.selection, trigger: backTaps)
    }

    private var request: some View {
        Form {
            Section {
                EmailField(email: $form.email).focused($isFocused).submitLabel(.send).onSubmit(send)
                if let error = form.emailError { FieldError(message: error) }
            } header: {
                Text("Enter your email and we'll send you a link to set a new password.").font(.subheadline).textCase(nil)
            }
            Section {
                SubmitButton(title: "Send reset link", isLoading: form.isSubmitting, action: send)
            } footer: {
                if let error = form.error { AuthErrorLabel(message: error).padding(.top, 12) }
            }
        }
        .readableWidth()
        .background(Color(.systemGroupedBackground))
        .disabled(form.isSubmitting)
        .navigationTitle("Reset your password")
        .onAppear { isFocused = true }
    }

    private var sent: some View {
        ContentUnavailableView {
            Label("Check your inbox", systemImage: "envelope.open")
        } description: {
            Text("We sent a password-reset link to\n\(Text(AuthValidation.maskEmail(form.email)).bold())\nThe link expires in 1 hour.")
        } actions: {
            if let error = form.error { AuthErrorLabel(message: error) }
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let seconds = form.cooldown(at: timeline.date)
                Button(seconds > 0 ? "Send again in \(seconds)s" : "Send again", action: send)
                    .monospacedDigit()
                    .disabled(seconds > 0 || form.isSubmitting)
            }
            Button("Back to sign in") {
                backTaps += 1
                dismiss()
            }
            .buttonStyle(.glassProminent)
        }
    }

    private func send() { Task { await form.send() } }
}
