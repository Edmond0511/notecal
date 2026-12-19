import NoteCalKit
import SwiftUI

struct HealthConnectStep: View {
    private enum Failure: String {
        case denied = "Authorization was denied. You can connect later from Settings → Apple Health."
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
        VStack(spacing: 0) {
            toggle("Connect to Apple Health", "heart",
                   settings.healthEnabled ? "Connected. Your meals and weight will sync with the Health app."
                       : "Sync your meals, water, and weight with the Health app. You can change this anytime in Settings.",
                   isOn: Binding { settings.healthEnabled || isAuthorizing } set: { isOn in
                       if isOn { Task { await connect() } } else { confirmsDisconnect = true }
                   })
                   .disabled(isAuthorizing)
            if settings.healthEnabled {
                Divider().padding(.vertical, 12)
                toggle("Push Nutrition", "fork.knife",
                       settings.pushNutritionEnabled ? "Calories and macros from logged meals appear in the Health app." : "Nutrition data stays inside NoteCal.",
                       isOn: Binding { settings.pushNutritionEnabled } set: { isOn in update { $0.pushNutritionEnabled = isOn } })
                Divider().padding(.vertical, 12)
                toggle("Sync Weight", "scalemass",
                       settings.weightSyncEnabled ? "Weights flow both directions between NoteCal and Health." : "Weight is local to NoteCal.",
                       isOn: Binding { settings.weightSyncEnabled } set: { isOn in update { $0.weightSyncEnabled = isOn } })
                if settings.weightSyncEnabled {
                    Divider().padding(.vertical, 12)
                    Button {
                        openURL(URL(string: "x-apple-health://")!) { if !$0 { failure = .noHealthApp } }
                    } label: {
                        HStack {
                            label("Open Health App", "arrow.up.forward.app", "Set NoteCal as the default weight source under Browse → Body Measurements.")
                            Spacer()
                            Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onboardingCard()
        .sensoryFeedback(.impact(weight: .light), trigger: settings)
        .onAppear(perform: reload)
        .alert("Disconnect from Apple Health?", isPresented: $confirmsDisconnect) {
            Button("Cancel", role: .cancel) {}
            Button("Disconnect", role: .destructive) { disconnect() }
        } message: {
            Text("Existing data in Health stays put. NoteCal will stop reading and writing.")
        }
        .alert(failure == .noHealthApp ? "Could not open Health" : "Apple Health",
               isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }, presenting: failure) { _ in } message: { Text($0.rawValue) }
    }

    private func toggle(_ title: String, _ symbol: String, _ description: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { label(title, symbol, description) }
    }

    private func label(_ title: String, _ symbol: String, _ description: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(description).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(.primary)
        }
    }

    private func connect() async {
        isAuthorizing = true
        defer { isAuthorizing = false }
        guard await HealthClient().requestAuthorization() else {
            failure = .denied
            return
        }
        guard update({ ($0.healthEnabled, $0.healthAuthRevoked) = (true, false) }) else { return }
        // Not awaited: the first import may take long, and the step is already connected.
        Task { await session.services?.startHealthSync() }
    }

    private func disconnect() {
        guard update({ $0.healthEnabled = false }) else { return }
        Task { await session.services?.stopHealthSync() }
    }

    private func reload() {
        guard let services = session.services, let stored = try? HealthSettings.load(from: services.defaults) else { return }
        settings = stored
    }

    @discardableResult private func update(_ change: (inout HealthSettings) -> Void) -> Bool {
        guard let services = session.services else { return false }
        do {
            // Reloaded first, because a running sync also writes these settings.
            var stored = try HealthSettings.load(from: services.defaults)
            change(&stored)
            try stored.save(to: services.defaults)
            settings = stored
            return true
        } catch {
            failure = .notSaved
            return false
        }
    }
}
