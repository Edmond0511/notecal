import NoteCalKit
import SwiftUI

struct AppleHealthView: View {
    private enum Failure: String {
        case denied = "Authorization was denied. You can enable it later in Settings → Privacy & Security → Health."
        case notSaved = "Could not save your Apple Health settings. Please try again."
        case noHealthApp = "Open the Health app manually."
    }

    @Environment(AppSession.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var settings = HealthSettings()
    @State private var isAuthorizing = false
    @State private var confirmsDisconnect = false
    @State private var failure: Failure?

    var body: some View {
        Form {
            if settings.healthAuthRevoked {
                Label("Apple Health permission was revoked. Re-enable it in iOS Settings → Privacy & Security → Health → NoteCal.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.settingsError)
            }
            Section {
                Toggle(isOn: Binding { settings.healthEnabled || isAuthorizing } set: { isOn in
                    if isOn { Task { await connect() } } else { confirmsDisconnect = true }
                }) { Label { Text("Connect to Apple Health") } icon: { SettingsIcon.heart } }
                    .disabled(isAuthorizing)
            } footer: {
                Text(settings.healthEnabled ? "NoteCal is reading and writing weight & nutrition data with Apple Health."
                    : "Sync your meals, water, and weight bidirectionally with the Health app.")
            }
            if settings.healthEnabled { connectedSections }
        }
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.default, value: settings)
        .onAppear(perform: reload)
        .alert("Disconnect from Apple Health?", isPresented: $confirmsDisconnect) {
            Button("Cancel", role: .cancel) {}
            Button("Disconnect", role: .destructive, action: disconnect)
        } message: {
            Text("Existing data in Health stays put. NoteCal will stop reading and writing.")
        }
        .alert(failure == .noHealthApp ? "Could not open Health" : "Apple Health",
               isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }, presenting: failure) { _ in } message: { Text($0.rawValue) }
    }

    @ViewBuilder private var connectedSections: some View {
        Section {
            Toggle(isOn: Binding { settings.pushNutritionEnabled } set: { isOn in update { $0.pushNutritionEnabled = isOn } }) {
                Label { Text("Push Nutrition") } icon: { SettingsIcon.meal }
            }
        } footer: {
            Text(settings.pushNutritionEnabled
                ? "Logged meals are written to Health: calories, protein, fat, carbs, fiber, sugar, sodium, potassium, water."
                : "Nutrition data stays inside NoteCal.")
        }
        Section {
            Toggle(isOn: Binding { settings.weightSyncEnabled } set: { isOn in update { $0.weightSyncEnabled = isOn } }) {
                Label { Text("Sync Weight") } icon: { SettingsIcon.scale }
            }
        } footer: {
            Text(settings.weightSyncEnabled ? "Weights flow both directions. Tap Open Health below to set NoteCal as the default source."
                : "Weight is local to NoteCal.")
        }
        if settings.weightSyncEnabled {
            Section {
                Button {
                    openURL(URL(string: "x-apple-health://")!) { if !$0 { failure = .noHealthApp } }
                } label: { Label { Text("Open Health App") } icon: { SettingsIcon.open } }
            } footer: {
                Text("Set NoteCal as the default weight source under Browse → Body Measurements → Weight.")
            }
        }
        if let lastPull = settings.lastHealthPull {
            Section {} footer: { Text("Last synced \(lastPull.formatted(date: .numeric, time: .standard))") }
        }
    }

    private func connect() async {
        isAuthorizing = true
        defer { isAuthorizing = false }
        guard await HealthClient().requestAuthorization() else { return failure = .denied }
        guard update({ ($0.healthEnabled, $0.healthAuthRevoked) = (true, false) }) else { return }
        // Not awaited here: the first import may take long, and the switch is already on.
        Task {
            await session.services?.startHealthSync()
            reload()
        }
    }

    private func disconnect() {
        guard update({ $0.healthEnabled = false }) else { return }
        Task { await session.services?.stopHealthSync() }
    }

    private func reload() { update { _ in } }

    @discardableResult private func update(_ change: (inout HealthSettings) -> Void) -> Bool {
        guard let services = session.services else { return false }
        do {
            // Reloaded first, because a running sync also writes these settings.
            let stored = try HealthSettings.load(from: services.defaults)
            settings = stored
            change(&settings)
            if settings != stored { try settings.save(to: services.defaults) }
            return true
        } catch {
            failure = .notSaved
            return false
        }
    }
}
