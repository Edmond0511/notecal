import NoteCalKit
import SwiftUI

struct PreferencesView: View {
    @Environment(AppSession.self) private var session
    @State private var settings = AppSettings()
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Picker(selection: Binding { settings.entryMode } set: { mode in update { try $0.setEntryMode(mode) } }) {
                    Text("Freeform").tag(EntryMode.freeform)
                    Text("Dash").tag(EntryMode.dash)
                } label: { Label("Entry Mode", systemImage: "list.bullet") }
            } footer: {
                Text(settings.entryMode == .dash ? "Each food entry begins with a dash (- ). New lines auto-insert dashes."
                    : "Any non-empty line is treated as a food entry. No dash prefix needed.")
            }
            Section {
                Toggle(isOn: Binding { settings.enterOnlyMode } set: { isOn in update { try $0.setEnterOnlyMode(isOn) } }) {
                    Label("Submit on Enter", systemImage: "return")
                }
            } footer: {
                Text(settings.enterOnlyMode ? "Entries are only sent for nutrition lookup when you press Enter."
                    : "Entries are automatically sent for lookup after you stop typing.")
            }
        }
        .navigationTitle("Preferences")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: settings.entryMode)
        .onAppear { update { _ in } }
        .settingsErrorAlert($errorMessage)
    }

    private func update(_ change: (SettingsStore) throws -> Void) {
        guard let store = SettingsStore(session: session) else { return }
        do {
            try change(store)
            settings = try store.current()
        } catch { errorMessage = error.localizedDescription }
    }
}
