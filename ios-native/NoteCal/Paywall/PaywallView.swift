import NoteCalKit
import SafariServices
import SwiftUI

struct PaywallView: View {
    /// Opened because the free entries are used up.
    var ranOut = false
    let onClose: () -> Void
    @Environment(AppSession.self) private var session

    var body: some View {
        if let subscriptions = session.subscriptions {
            PaywallContent(subscriptions: subscriptions, usedEntries: usedEntries, onClose: onClose)
        } else {
            ProgressView()
        }
    }

    private var usedEntries: Int? {
        guard ranOut, let status = session.freeEntries?.status, status.remaining == 0 else { return nil }
        return status.limit
    }
}

extension PaywallPlans {
    @MainActor init(_ subscriptions: SubscriptionService) {
        self.init(offering: subscriptions.offering, offeringError: subscriptions.offeringError, trialEligible: subscriptions.yearlyTrialEligible)
    }
}

private struct PaywallContent: View {
    let subscriptions: SubscriptionService
    var usedEntries: Int?
    let onClose: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var iconWidth = 24
    @State private var selection = PaywallPlans.Plan.yearly
    @State private var isPurchasing = false
    @State private var isRestoring = false
    @State private var isRetrying = false
    @State private var becamePro = false
    @State private var notice: Notice?
    @State private var legalPage: LegalPage?

    private var plans: PaywallPlans { PaywallPlans(subscriptions) }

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
        .safeAreaBar(edge: .bottom) {
            PrimaryButton(title: "Continue", action: onClose).padding(24).readableWidth()
        }
    }

    private var offer: some View {
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(minHeight: 64, maxHeight: .infinity)
                        .background {
                            // Runs up behind the navigation bar and off the top of the screen.
                            StillWater().padding(.top, -240).padding(.bottom, -24)
                        }
                        .zIndex(-1)
                    VStack(alignment: .leading, spacing: 20) {
                        if let usedEntries { Text("You've used your \(usedEntries) free entries").font(.headline) }
                        brand
                        features
                        planSection.padding(.top, 12)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
                    .readableWidth()
                    if typeSize.isAccessibilitySize { bottomBar }
                }
                .frame(minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaBar(edge: .bottom) {
            // Large text would leave no room to scroll the plans above a pinned bar.
            if !typeSize.isAccessibilitySize { bottomBar }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var brand: some View {
        HStack(spacing: 10) {
            Text("NoteCal").font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.5)
            ProBadge(height: 32, relativeTo: .largeTitle)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 14) {
            feature("Type meals in your own words", icon: "pencil")
            feature("Say what you ate", icon: "mic")
            feature("Snap a photo of your plate", icon: "camera")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func feature(_ title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(.secondary).frame(width: iconWidth).accessibilityHidden(true)
            Text(title).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var planSection: some View {
        if plans.phase == .unavailable {
            VStack(spacing: 4) {
                Text("Couldn't load plans").font(.headline)
                Text("Check your connection and try again.").font(.subheadline).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 104)
        } else {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                if plans.phase == .loading {
                    PlanCard.loading
                    PlanCard.loading
                }
                if plans.yearly != nil {
                    PlanCard(title: "Yearly", price: plans.yearlyPrice, subtitle: plans.yearlySubtitle, isSelected: plan == .yearly) {
                        selection = .yearly
                    }
                }
                if plans.monthly != nil {
                    PlanCard(title: "Monthly", price: plans.monthlyPrice, subtitle: "Billed monthly", isSelected: plan == .monthly) {
                        selection = .monthly
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            if plans.phase == .unavailable {
                PrimaryButton(title: "Try Again", isBusy: isRetrying, action: retry)
            } else {
                PrimaryButton(title: plans.callToAction(for: plan), isBusy: isPurchasing, action: purchase)
                    .disabled(plans.package(for: plan) == nil)
                Text(plans.summary(for: plan))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)
                    .opacity(plans.phase == .ready ? 1 : 0)
                    .accessibilityHidden(plans.phase != .ready)
            }
            let links = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            links {
                footerLink(isRestoring ? "Restoring…" : "Restore", action: restore).disabled(isRestoring)
                footerLink("Terms") { legalPage = .terms }.accessibilityAddTraits(.isLink)
                footerLink("Privacy") { legalPage = .privacy }.accessibilityAddTraits(.isLink)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .readableWidth()
        .background(Color(.systemGroupedBackground))
    }

    private func footerLink(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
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

private struct PlanCard: View {
    let title: String
    let price: String
    let subtitle: String
    let isSelected: Bool
    let action: () -> Void

    private static let shape = RoundedRectangle(cornerRadius: 20)

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.primary : Color(light: Color(.tertiaryLabel), dark: Color(.secondaryLabel)))
                }
                .padding(.bottom, 4)
                Text(price).font(.title3.bold())
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(.secondarySystemGroupedBackground), in: Self.shape)
            .overlay {
                Self.shape.strokeBorder(isSelected ? Color.primary : Color(.separator), lineWidth: isSelected ? 2 : 0.5)
            }
            .contentShape(Self.shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    static var loading: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach([64.0, 88, 76], id: \.self) { Capsule().frame(width: $0, height: 12) }
        }
        .skeleton()
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: shape)
        .accessibilityElement()
        .accessibilityLabel("Loading plans")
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
        .mainActionStyle()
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

#Preview("Loading") {
    PaywallContent(subscriptions: SubscriptionService(reconcile: {})) {}
}
