import NoteCalKit
import SafariServices
import SwiftUI

struct PaywallView: View {
    let onClose: () -> Void
    @Environment(AppSession.self) private var session

    var body: some View {
        if let subscriptions = session.subscriptions {
            PaywallContent(subscriptions: subscriptions, onClose: onClose)
        } else {
            ProgressView()
        }
    }
}

private struct PaywallContent: View {
    let subscriptions: SubscriptionService
    let onClose: () -> Void

    @State private var selection = PaywallPlans.Plan.yearly
    @State private var isPurchasing = false
    @State private var isRestoring = false
    @State private var isRetrying = false
    @State private var becamePro = false
    @State private var notice: Notice?
    @State private var legalPage: LegalPage?

    private var plans: PaywallPlans {
        PaywallPlans(
            offering: subscriptions.offering,
            offeringError: subscriptions.offeringError,
            trialEligible: subscriptions.yearlyTrialEligible
        )
    }

    private var plan: PaywallPlans.Plan { plans.resolve(selection) }

    var body: some View {
        NavigationStack {
            Group {
                // Skipped right after a purchase so this does not flash while the paywall closes.
                if subscriptions.isPro, !becamePro { alreadyPro } else { offer }
            }
            .background(Color(.systemGroupedBackground))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close paywall", systemImage: "xmark", action: onClose)
                        .labelStyle(.iconOnly)
                        .tint(.secondary)
                }
            }
        }
        .tint(.paywallAccent)
        .onChange(of: subscriptions.isPro) { _, isPro in
            guard isPro else { return }
            becamePro = true
            onClose()
        }
        .alert(
            notice?.title ?? "",
            isPresented: Binding { notice != nil } set: { if !$0 { notice = nil } },
            presenting: notice
        ) { _ in } message: { Text($0.message) }
        .sheet(item: $legalPage) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    private var alreadyPro: some View {
        VStack(spacing: 32) {
            Text("NoteCal Pro").font(.largeTitle.bold())
            Text("You're already Pro.").font(.headline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: "Continue", action: onClose).padding(24).readableWidth()
        }
    }

    private var offer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("NoteCal Pro").font(.largeTitle.bold())
                Text("Unlimited AI logging, saved meals, multi-device sync, and personalised macro goals.")
                    .foregroundStyle(.secondary)
                planSection.padding(.top, 16)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
    }

    @ViewBuilder private var planSection: some View {
        switch plans.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 96)
        case .unavailable:
            VStack(spacing: 8) {
                Text("Couldn't load plans").font(.headline)
                Text("Check your connection and try again.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                PrimaryButton(title: "Retry", isBusy: isRetrying, action: retry)
                    .frame(width: 160)
                    .padding(.top, 12)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
        case .ready:
            VStack(spacing: 12) {
                if plans.yearly != nil {
                    PlanRow(
                        title: "Yearly", price: plans.yearlyPrice, subtitle: plans.yearlySubtitle,
                        badge: "Best Deal", isSelected: plan == .yearly
                    ) { selection = .yearly }
                }
                if plans.monthly != nil {
                    PlanRow(
                        title: "Monthly", price: plans.monthlyPrice, subtitle: "Billed monthly",
                        isSelected: plan == .monthly
                    ) { selection = .monthly }
                }
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 14) {
            if plans.phase != .unavailable {
                VStack(spacing: 4) {
                    if plans.showsTrial(for: plan) { Text("No payment today.").fontWeight(.medium) }
                    Text(plans.summary(for: plan)).foregroundStyle(.secondary)
                }
                .font(.footnote)
                .multilineTextAlignment(.center)
                PrimaryButton(title: plans.callToAction(for: plan), isBusy: isPurchasing, action: purchase)
                    .disabled(plans.package(for: plan) == nil)
            }
            HStack(spacing: 10) {
                Button(isRestoring ? "Restoring…" : "Restore", action: restore).disabled(isRestoring)
                Text("·").accessibilityHidden(true)
                Button("Terms") { legalPage = .terms }.accessibilityAddTraits(.isLink)
                Text("·").accessibilityHidden(true)
                Button("Privacy") { legalPage = .privacy }.accessibilityAddTraits(.isLink)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .tint(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .readableWidth()
        .background(Color(.systemGroupedBackground))
    }

    private func purchase() {
        guard let package = plans.package(for: plan) else { return }
        isPurchasing = true
        Task {
            defer { isPurchasing = false }
            do throws(SubscriptionError) {
                _ = try await subscriptions.purchase(package)
            } catch {
                notice = Notice(title: "Purchase failed", error: error)
            }
        }
    }

    private func restore() {
        isRestoring = true
        Task {
            defer { isRestoring = false }
            do throws(SubscriptionError) {
                guard try await !subscriptions.restore() else { return }
                notice = Notice(title: "No purchases found", message: "We couldn’t find a previous purchase on this Apple ID.")
            } catch {
                notice = Notice(title: "Restore failed", error: error)
            }
        }
    }

    private func retry() {
        isRetrying = true
        Task {
            await subscriptions.refreshOffering()
            isRetrying = false
        }
    }
}

private struct PlanRow: View {
    let title: String
    let price: String
    let subtitle: String
    var badge: String?
    let isSelected: Bool
    let action: () -> Void

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18) }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.paywallAccent : Color(.tertiaryLabel))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title3.bold())
                    Text(price).font(.headline)
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.paywallAccent, in: .capsule)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(18)
            .background(isSelected ? Color.paywallAccent.opacity(0.08) : Color(.secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.strokeBorder(isSelected ? Color.paywallAccent : Color(.separator), lineWidth: isSelected ? 1.5 : 0.5)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PrimaryButton: View {
    let title: String
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).fontWeight(.semibold).opacity(isBusy ? 0 : 1)
                if isBusy { ProgressView() }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(isBusy)
    }
}

private struct Notice {
    let title: String
    let message: String
}

extension Notice {
    fileprivate init(title: String, error: SubscriptionError) {
        self.title = title
        message = if case .store(let message) = error { message } else { "Something went wrong. Please try again." }
    }
}

private enum LegalPage: String, Identifiable {
    case terms, privacy

    var id: Self { self }
    var url: URL { URL(string: "https://notecal.app/\(rawValue)")! }
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

extension Color {
    fileprivate static let paywallAccent = Color(red: 26 / 255, green: 104 / 255, blue: 114 / 255)
}

#Preview("Loading") {
    PaywallContent(subscriptions: SubscriptionService(reconcile: {})) {}
}
