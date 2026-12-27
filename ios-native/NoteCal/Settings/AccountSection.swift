import Auth
import AuthenticationServices
import NoteCalKit
import SwiftUI

struct AccountRow: View {
    let user: User
    let profile: UserProfile?
    let isPro: Bool

    var body: some View {
        let lines = [name, email, "Signed in with \(provider)"].compactMap { $0 }
        HStack(spacing: 12) {
            ProfilePicture(url: photoURL, name: name ?? email ?? provider)
            VStack(alignment: .leading, spacing: 2) {
                Text(lines[0]).font(.headline)
                if lines.count > 1 {
                    Text(lines[1]).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if isPro { ProBadge().dynamicTypeSize(...DynamicTypeSize.xxLarge) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var name: String? {
        let name = [profile?.firstName, profile?.lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return name.isEmpty ? nil : name
    }

    private var email: String? {
        user.email.flatMap { $0.isEmpty ? nil : $0 }
    }

    private var provider: String {
        let provider = user.appMetadata["provider"]?.stringValue ?? "email"
        return provider.prefix(1).uppercased() + provider.dropFirst()
    }

    private var photoURL: URL? {
        (user.userMetadata["avatar_url"] ?? user.userMetadata["picture"])?.stringValue.flatMap(URL.init)
    }
}

struct AccountActions: View {
    private enum Prompt {
        case deleteAccount, subscriptionContinues, deleteForGood, deleteFailed(String)

        var title: String {
            switch self {
            case .deleteAccount: "Delete Account?"
            case .subscriptionContinues: "Your subscription will continue"
            case .deleteForGood: "Are you sure?"
            case .deleteFailed: "Error"
            }
        }

        var message: String {
            switch self {
            case .deleteAccount: "This will permanently delete your account and all associated data. This action cannot be undone."
            case .subscriptionContinues:
                "Deleting your account won't cancel your subscription. It's managed by Apple and will keep billing until you cancel it in Settings → Apple ID → Subscriptions."
            case .deleteForGood: "All your food entries, saved entries, weight data, goals, and nutrition history will be permanently deleted."
            case .deleteFailed(let reason): "Failed to delete account. \(reason)"
            }
        }
    }

    private enum Work { case signingOut, deleting }

    @Environment(AppSession.self) private var session
    @Environment(\.authorizationController) private var authorizationController
    @Binding var isBusy: Bool
    @Binding var managesSubscriptions: Bool
    @State private var work: Work?
    @State private var prompt: Prompt?
    @State private var showsPrompt = false
    @State private var failures = 0

    var body: some View {
        Section {
            row("Sign Out", isWorking: work == .signingOut, action: signOut)
            row("Delete Account", isWorking: work == .deleting, role: .destructive) {
                // Apple keeps billing a subscription after the account is gone.
                ask(session.subscriptions?.hasActiveSubscription == true ? .subscriptionContinues : .deleteAccount)
            }
        }
        .disabled(isBusy)
        .alert(prompt?.title ?? "", isPresented: $showsPrompt, presenting: prompt, actions: buttons) { Text($0.message) }
        .sensoryFeedback(.error, trigger: failures)
    }

    private func row(_ title: String, isWorking: Bool = false, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Text(title).opacity(isWorking ? 0 : 1).overlay { if isWorking { ProgressView() } }.frame(maxWidth: .infinity)
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }

    @ViewBuilder private func buttons(_ prompt: Prompt) -> some View {
        switch prompt {
        case .deleteAccount:
            Button("Cancel", role: .cancel) {}
            Button("Delete Account", role: .destructive) { ask(.deleteForGood) }
        case .subscriptionContinues:
            Button("Cancel", role: .cancel) {}
            Button("Manage Subscription") { managesSubscriptions = true }
            Button("Delete Anyway", role: .destructive) { ask(.deleteForGood) }
        case .deleteForGood:
            Button("Cancel", role: .cancel) {}
            Button("Yes, Delete Everything", role: .destructive, action: deleteAccount)
        case .deleteFailed:
            Button("OK") {}
        }
    }

    /// Waits a turn, because an alert cannot open while the button of another one is still closing it.
    private func ask(_ next: Prompt) {
        Task { (prompt, showsPrompt) = (next, true) }
    }

    private func signOut() {
        run(.signingOut) {
            // A failed switch shows on the launch screen, which replaces this sheet.
            do { try await session.signOut() } catch { failures += 1 }
        }
    }

    private func deleteAccount() {
        run(.deleting) {
            do {
                try await session.deleteAccount(appleCode: appleCode())
                // The deletion signs out and tears down this sheet, so a `.sensoryFeedback` here would not play.
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch ASAuthorizationError.canceled {
                // Backing out of the Apple prompt keeps the account.
            } catch {
                failures += 1
                ask(.deleteFailed(error.localizedDescription))
            }
        }
    }

    /// Apple only gives a code after a new sign-in. Any problem other than a cancel must not block the deletion.
    private func appleCode() async throws -> String? {
        guard session.user?.identities?.contains(where: { $0.provider == "apple" }) == true else { return nil }
        do {
            let result = try await authorizationController.performRequest(ASAuthorizationAppleIDProvider().createRequest())
            guard case .appleID(let credential) = result else { return nil }
            return credential.authorizationCode.map { String(decoding: $0, as: UTF8.self) }
        } catch ASAuthorizationError.canceled {
            throw ASAuthorizationError(.canceled)
        } catch {
            return nil
        }
    }

    private func run(_ work: Work, _ action: @escaping () async -> Void) {
        (self.work, isBusy) = (work, true)
        Task {
            await action()
            (self.work, isBusy) = (nil, false)
        }
    }
}
