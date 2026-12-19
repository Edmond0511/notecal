import NoteCalKit
import SwiftUI

struct SettingsView: View {
    enum Destination { case nutritionTargets, goalsSetup }

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    // Not `@Query`: it crashes when signing out closes the store under this sheet.
    @State private var goals: UserGoals?
    @State private var settings = AppSettings()
    @State private var lastSynced: Date?
    @State private var showsGoalsSetup = false
    @State private var showsWeight = false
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
                    } footer: {
                        if let lastSynced { Label("Last synced \(SettingsFormat.syncTime(lastSynced))", systemImage: "checkmark.icloud") }
                    }
                }
                Section("Account") {
                    if let goals {
                        link("Personal Info", "person") { PersonalInfoView(goals: goals, settings: settings) }
                    }
                    link("Preferences", "slider.horizontal.3") { PreferencesView() }
                }
                Section("General") {
                    sheetRow("Goals Setup", "flag") { showsGoalsSetup = true }
                    if let goals {
                        link("Nutrition Targets", "carrot") { NutritionTargetsView(goals: goals) }
                    }
                    sheetRow("Weight Tracking", "scalemass") { showsWeight = true }
                    link("Notifications", "bell") { NotificationsView() }
                    link("Apple Health", "heart") { AppleHealthView() }
                    link("Calendar Legend", "calendar") { CalendarLegendView() }
                }
                Section("About") {
                    LabeledContent { Text(Self.version) } label: { label("Version", "info.circle") }
                }
                Section("Legal") {
                    Link(destination: URL(string: "https://notecal.app/terms")!) { label("Terms of Service", "doc.text") }
                    Link(destination: URL(string: "https://notecal.app/privacy")!) { label("Privacy Policy", "checkmark.shield") }
                }
                if session.user != nil { AccountActions(isBusy: $isBusy) }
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
        .sheet(isPresented: $showsGoalsSetup, onDismiss: load) { GoalsSetupView(goals: goals, units: settings.preferredUnits) }
        .sheet(isPresented: $showsWeight, onDismiss: load) { WeightView() }
        .settingsErrorAlert($errorMessage)
    }

    private static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    private func link(_ title: String, _ symbol: String, @ViewBuilder destination: @escaping () -> some View) -> some View {
        NavigationLink(destination: destination) { label(title, symbol) }
    }

    private func sheetRow(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                label(title, symbol)
                Spacer()
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color(.tertiaryLabel)).accessibilityHidden(true)
            }
        }
    }

    private func label(_ title: String, _ symbol: String) -> some View { Label(title, systemImage: symbol).foregroundStyle(Color.primary) }

    /// After `load`, because both screens start from the stored goals.
    private func openInitialDestination() {
        switch initialDestination {
        case .nutritionTargets where goals != nil:
            var transaction = Transaction()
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
            lastSynced = try SyncState.load(from: services.defaults).lastPull
        } catch { errorMessage = error.localizedDescription }
    }
}
