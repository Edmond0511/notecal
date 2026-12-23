import NoteCalCore
import NoteCalKit
import SwiftUI

struct PreferencesView: View {
    @Environment(AppSession.self) private var session
    @State private var settings = AppSettings()
    @State private var lastSynced: Date?
    @State private var selections = 0
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding { settings.enterOnlyMode } set: { isOn in update { try $0.setEnterOnlyMode(isOn) } }) {
                    label("Submit on Enter", .enter)
                }
            } header: {
                Text("Logging")
            } footer: {
                Text(settings.enterOnlyMode ? "Entries are only looked up when you press Enter."
                    : "Entries are looked up shortly after you stop typing.")
            }
            Section {
                picker("Weight", .scale, [.metric, .imperial], selected: settings.preferredUnits, name: WeightFormat.unit) {
                    try await $0.setPreferredUnits($1)
                }
                picker("Water", .water, WaterUnits.WaterUnit.allCases, selected: settings.waterUnit ?? .ml, name: \.rawValue) {
                    try $0.setWaterUnit($1)
                }
            } header: {
                Text("Units")
            } footer: {
                Text("Log Water opens in your water unit.")
            }
            Section("Calendar") {
                picker("Week Starts On", .calendar, WeekStart.allCases, selected: settings.weekStart ?? .sunday, name: \.rawValue.capitalized) {
                    try $0.setWeekStart($1)
                }
            }
            Section {
                if let lastSynced {
                    LabeledContent { Text(SettingsFormat.syncTime(lastSynced)) } label: { label("Last Synced", .cloud) }
                }
                ClearCacheButton()
            } header: {
                Text("Data")
            } footer: {
                Text("The cache keeps recent AI answers on this device.")
            }
        }
        .navigationTitle("Preferences")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onChange(of: session.firstSyncDone) { load() }
        .sensoryFeedback(.selection, trigger: selections)
        .settingsErrorAlert($errorMessage)
    }

    private func label(_ title: String, _ icon: SettingsIcon) -> some View {
        Label { Text(title) } icon: { icon }
    }

    private func picker<Value: Hashable & Sendable>(
        _ title: String, _ icon: SettingsIcon, _ values: [Value], selected: Value, name: @escaping (Value) -> String,
        save: @escaping @MainActor (SettingsStore, Value) async throws -> Void
    ) -> some View {
        Picker(selection: Binding { selected } set: { value in
            guard value != selected else { return }
            selections += 1
            update { try await save($0, value) }
        }) {
            ForEach(values, id: \.self) { Text(name($0)) }
        } label: { label(title, icon) }
    }

    private func update(_ change: @escaping @MainActor (SettingsStore) async throws -> Void) {
        guard let store = SettingsStore(session: session) else { return }
        Task {
            do { try await change(store) } catch { errorMessage = error.localizedDescription }
            // Also after a failure, which can follow the save.
            load()
        }
    }

    private func load() {
        guard let services = session.services else { return }
        do {
            settings = try AppSettings.load(from: services.defaults)
            lastSynced = try SyncState.load(from: services.defaults).lastPull
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct ClearCacheButton: View {
    private enum Prompt {
        case clearCache, cacheCleared(Int)

        var title: String {
            switch self {
            case .clearCache: "Clear nutrition cache?"
            case .cacheCleared: "Cache cleared"
            }
        }

        var message: String {
            switch self {
            case .clearCache: "This removes cached AI nutrition resolutions on this device. Future entries will be re-resolved by the AI."
            case .cacheCleared(let count): "\(count) cached entr\(count == 1 ? "y" : "ies") removed."
            }
        }
    }

    @Environment(AppSession.self) private var session
    @State private var prompt: Prompt?
    @State private var showsPrompt = false
    @State private var successes = 0

    var body: some View {
        Button { ask(.clearCache) } label: {
            Label { Text("Clear Nutrition Cache") } icon: { SettingsIcon.eraser }.foregroundStyle(Color.primary)
        }
        .alert(prompt?.title ?? "", isPresented: $showsPrompt, presenting: prompt, actions: buttons) { Text($0.message) }
        .sensoryFeedback(.success, trigger: successes)
    }

    @ViewBuilder private func buttons(_ prompt: Prompt) -> some View {
        switch prompt {
        case .clearCache:
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive, action: clearCache)
        case .cacheCleared:
            Button("OK") {}
        }
    }

    // Waits a turn, because an alert cannot open while the button of another one is still closing it.
    private func ask(_ next: Prompt) {
        Task { (prompt, showsPrompt) = (next, true) }
    }

    private func clearCache() {
        guard let services = session.services else { return }
        let count = NutritionCache(defaults: services.defaults).clear(userId: services.userID)
        successes += 1
        ask(.cacheCleared(count))
    }
}
