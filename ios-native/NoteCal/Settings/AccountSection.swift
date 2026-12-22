import Auth
import NoteCalKit
import StoreKit
import SwiftUI

struct AccountRow: View {
    let user: User
    let profile: UserProfile?
    let isPro: Bool

    var body: some View {
        HStack(spacing: 14) {
            avatar.frame(width: 48, height: 48).clipShape(.circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(name ?? user.email ?? "").font(.headline).lineLimit(1)
                    if isPro {
                        HStack(spacing: 3) {
                            Image(systemName: "sparkles")
                            Text("Pro")
                        }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tint)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.tint.opacity(0.12), in: .capsule)
                            .fixedSize()
                    }
                }
                Text("Signed in with \(provider)").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var name: String? {
        let name = [profile?.firstName, profile?.lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return name.isEmpty ? nil : name
    }

    private var provider: String {
        let provider = user.appMetadata["provider"]?.stringValue ?? "email"
        return provider.prefix(1).uppercased() + provider.dropFirst()
    }

    private var avatar: some View {
        let url = (user.userMetadata["avatar_url"] ?? user.userMetadata["picture"])?.stringValue.flatMap(URL.init)
        return AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: {
            Text((name ?? user.email ?? "").prefix(1).uppercased())
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGray5))
        }
    }
}

struct AccountActions: View {
    private enum Prompt {
        case clearCache, cacheCleared(Int), deleteAccount, subscriptionContinues, deleteForGood, deleteFailed(String)

        var title: String {
            switch self {
            case .clearCache: "Clear nutrition cache?"
            case .cacheCleared: "Cache cleared"
            case .deleteAccount: "Delete Account?"
            case .subscriptionContinues: "Your subscription will continue"
            case .deleteForGood: "Are you sure?"
            case .deleteFailed: "Error"
            }
        }

        var message: String {
            switch self {
            case .clearCache: "This removes cached AI nutrition resolutions on this device. Future entries will be re-resolved by the AI."
            case .cacheCleared(let count): "\(count) cached entr\(count == 1 ? "y" : "ies") removed."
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
    @Binding var isBusy: Bool
    @State private var work: Work?
    @State private var prompt: Prompt?
    @State private var showsPrompt = false
    @State private var managesSubscriptions = false
    @State private var successes = 0
    @State private var failures = 0

    var body: some View {
        Section {
            row("Clear Cache") { ask(.clearCache) }
            row("Sign Out", isWorking: work == .signingOut, action: signOut)
            row("Delete Account", isWorking: work == .deleting, role: .destructive) {
                // Apple keeps billing a subscription after the account is gone.
                ask(session.subscriptions?.hasActiveSubscription == true ? .subscriptionContinues : .deleteAccount)
            }
        }
        .disabled(isBusy)
        .alert(prompt?.title ?? "", isPresented: $showsPrompt, presenting: prompt, actions: buttons) { Text($0.message) }
        .manageSubscriptionsSheet(isPresented: $managesSubscriptions)
        .sensoryFeedback(.success, trigger: successes)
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
        case .clearCache:
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive, action: clearCache)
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
        case .cacheCleared, .deleteFailed:
            Button("OK") {}
        }
    }

    /// Waits a turn, because an alert cannot open while the button of another one is still closing it.
    private func ask(_ next: Prompt) {
        Task { (prompt, showsPrompt) = (next, true) }
    }

    private func clearCache() {
        guard let services = session.services else { return }
        let count = NutritionCache(defaults: services.defaults).clear(userId: services.userID)
        successes += 1
        ask(.cacheCleared(count))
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
                try await session.deleteAccount()
                // The deletion signs out and tears down this sheet, so a `.sensoryFeedback` here would not play.
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                failures += 1
                ask(.deleteFailed(error.localizedDescription))
            }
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
