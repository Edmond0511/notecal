import NoteCalKit
import SwiftUI

struct HealthConnectStep: View {
    private enum Failure: String {
        case denied = "Authorization was denied. You can connect later from Settings → Apple Health."
        case notSaved = "Could not save your Apple Health settings. Please try again."
    }

    @Environment(AppSession.self) private var session
    @State private var settings = HealthSettings()
    @State private var isAuthorizing = false
    @State private var confirmsDisconnect = false
    @State private var failure: Failure?

    var body: some View {
        Toggle(isOn: Binding { settings.healthEnabled || isAuthorizing } set: { isOn in
            if isOn { Task { await connect() } } else { confirmsDisconnect = true }
        }) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Connect to Apple Health").font(.headline)
                    Text(settings.healthEnabled ? "Connected. Your meals and weight will sync with the Health app."
                        : "Sync your meals, water, and weight with the Health app. You can change this anytime in Settings.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "heart").foregroundStyle(.primary)
            }
        }
        .disabled(isAuthorizing)
        .sensoryFeedback(.impact(weight: .light), trigger: settings)
        .onAppear(perform: reload)
        .alert("Disconnect from Apple Health?", isPresented: $confirmsDisconnect) {
            Button("Cancel", role: .cancel) {}
            Button("Disconnect", role: .destructive) { disconnect() }
        } message: {
            Text("Existing data in Health stays put. NoteCal will stop reading and writing.")
        }
        .alert("Apple Health", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }, presenting: failure) { _ in
        } message: { Text($0.rawValue) }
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
