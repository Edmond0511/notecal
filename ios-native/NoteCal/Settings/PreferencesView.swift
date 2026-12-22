import NoteCalKit
import SwiftUI

struct PreferencesView: View {
    @Environment(AppSession.self) private var session
    @State private var settings = AppSettings()
    @State private var errorMessage: String?

    var body: some View {
        Form {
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
