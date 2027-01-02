import NoteCalKit
import StoreKit
import SwiftUI

struct SettingsView: View {
    enum Destination { case nutritionTargets, goalsSetup }

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var goals: UserGoals?
    @State private var settings = AppSettings()
    @State private var showsGoalsSetup = false
    @State private var showsWeight = false
    @State private var showsPaywall = false
    @State private var managesSubscriptions = false
    @State private var isBusy = false
    @State private var errorMessage: String?
    @State private var showsNutritionTargets = false
    @State private var initialDestination: Destination?

    init(opening destination: Destination? = nil) { _initialDestination = State(initialValue: destination) }

    var body: some View {
        NavigationStack {
            List {
                if let user = session.user {
                    Section {
                        AccountRow(user: user, profile: settings.profile, isPro: session.subscriptions?.isPro == true)
                    }
                }
                Section("Account") {
                    if let goals {
                        link("Personal Info", .person) { PersonalInfoView(goals: goals, settings: settings) }
                    }
                    if session.user != nil { proRow }
                    link("Preferences", .sliders) { PreferencesView() }
                }
                Section("General") {
                    sheetRow("Goals Setup", .flag) { showsGoalsSetup = true }
                    if let goals {
                        link("Nutrition Targets", .target) { NutritionTargetsView(goals: goals) }
                    }
                    sheetRow("Weight Tracking", .scale) { showsWeight = true }
                    link("Notifications", .bell) { NotificationsView() }
                    link("Apple Health", .heart) { AppleHealthView() }
                }
                Section("About") {
                    FeedbackRow(appVersion: Self.version)
                    LabeledContent { Text(Self.version) } label: { label("Version", .info) }
                    Link(destination: URL(string: "https://notecal.app/terms")!) { label("Terms of Service", .document) }.opensLinksInApp()
                    Link(destination: URL(string: "https://notecal.app/privacy")!) { label("Privacy Policy", .shield) }.opensLinksInApp()
                }
                if session.user != nil { AccountActions(isBusy: $isBusy, managesSubscriptions: $managesSubscriptions) }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.disabled(isBusy) }
            }
            // Also runs after returning from a pushed screen.
            .onAppear {
                load()
                openInitialDestination()
            }
            .navigationDestination(isPresented: $showsNutritionTargets) {
                if let goals { NutritionTargetsView(goals: goals) }
            }
        }
        .interactiveDismissDisabled(isBusy)
        .onChange(of: session.firstSyncDone) { load() }
        .fullScreenCover(isPresented: $showsGoalsSetup, onDismiss: load) { GoalsSetupView(goals: goals, units: settings.preferredUnits) }
        .sheet(isPresented: $showsWeight, onDismiss: load) { WeightView() }
        .fullScreenCover(isPresented: $showsPaywall) { PaywallView { showsPaywall = false } }
        .manageSubscriptionsSheet(isPresented: $managesSubscriptions)
        .settingsErrorAlert($errorMessage)
    }

    private static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    @ViewBuilder private var proRow: some View {
        if session.subscriptions?.isPro != true {
            sheetRow("Upgrade to Pro", .pro) { showsPaywall = true }
        } else if session.subscriptions?.hasActiveSubscription == true {
            sheetRow("NoteCal Pro", .pro, value: "Active") { managesSubscriptions = true }
        } else {
            LabeledContent { Text("Active") } label: { label("NoteCal Pro", .pro) }
        }
    }

    private func link(_ title: String, _ icon: SettingsIcon, @ViewBuilder destination: @escaping () -> some View) -> some View {
        NavigationLink(destination: destination) { label(title, icon) }
    }

    private func sheetRow(_ title: String, _ icon: SettingsIcon, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                LabeledContent { if let value { Text(value).foregroundStyle(Color.secondary) } } label: { label(title, icon) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color(.tertiaryLabel)).accessibilityHidden(true)
            }
        }
    }

    private func label(_ title: String, _ icon: SettingsIcon) -> some View {
        Label { Text(title) } icon: { icon }.foregroundStyle(Color.primary)
    }

    /// After `load`, because both screens start from the stored goals.
    private func openInitialDestination() {
        switch initialDestination {
        case .nutritionTargets where goals != nil:
            var transaction = SwiftUI.Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { showsNutritionTargets = true }
        case nil: break
        default: showsGoalsSetup = true
        }
        initialDestination = nil
    }

    private func load() {
        guard let services = session.services else { return }
        do {
            goals = try GoalsStore(session: session)?.current()
            settings = try AppSettings.load(from: services.defaults)
        } catch { errorMessage = error.localizedDescription }
    }
}
