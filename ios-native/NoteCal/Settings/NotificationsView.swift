import NoteCalKit
import SwiftUI

struct NotificationsView: View {
    @Environment(AppSession.self) private var session
    @State private var settings = AppSettings()
    @State private var showsAddReminder = false
    @State private var isDenied = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding { settings.notificationsEnabled } set: { isOn in
                    update { isDenied = try await $0.setNotificationsEnabled(isOn) != isOn }
                }) { Label { Text("Enable Notifications") } icon: { SettingsIcon.bell } }
            }
            if settings.notificationsEnabled {
                Section("Meal Reminders") {
                    ForEach(settings.mealReminders, id: \.id, content: row)
                }
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if settings.notificationsEnabled { Button("Add Reminder", systemImage: "plus") { showsAddReminder = true } }
        }
        .animation(.default, value: settings.notificationsEnabled)
        .onAppear { update { _ in } }
        .sheet(isPresented: $showsAddReminder) {
            AddReminderView { name, time in update { try await $0.addReminder(name: name, time: time) } }
        }
        .alert("Notifications Disabled", isPresented: $isDenied) {} message: {
            Text("Please enable notifications in Settings to receive meal reminders.")
        }
        .settingsErrorAlert($errorMessage)
    }

    private func row(_ reminder: MealReminder) -> some View {
        HStack {
            Text(reminder.name)
            Spacer()
            DatePicker("\(reminder.name) time", selection: Binding { SettingsFormat.date(fromTime: reminder.time) } set: { date in
                update { try await $0.setReminderTime(id: reminder.id, time: SettingsFormat.time(from: date)) }
            }, displayedComponents: .hourAndMinute)
            .labelsHidden()
            Toggle(reminder.name, isOn: Binding { reminder.enabled } set: { _ in update { try await $0.toggleReminder(id: reminder.id) } })
                .labelsHidden()
        }
        .swipeActions {
            if !reminder.isDefault {
                Button("Delete", systemImage: "trash", role: .destructive) { update { try await $0.deleteReminder(id: reminder.id) } }
            }
        }
    }

    private func update(_ change: @escaping (SettingsStore) async throws -> Void) {
        guard let store = SettingsStore(session: session) else { return }
        Task {
            do { try await change(store) } catch { errorMessage = error.localizedDescription }
            // Also after a failure, which can follow the save.
            do { settings = try store.current() } catch { errorMessage = error.localizedDescription }
        }
    }
}

private struct AddReminderView: View {
    let onAdd: (_ name: String, _ time: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var time = SettingsFormat.date(fromTime: "12:00")
    @FocusState private var isNameFocused: Bool

    private var canAdd: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Reminder", text: $name).focused($isNameFocused).submitLabel(.done).onSubmit { if canAdd { add() } }
                DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
            }
            .navigationTitle("Add Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", action: add).disabled(!canAdd) }
            }
        }
        .onAppear { isNameFocused = true }
    }

    private func add() {
        onAdd(name, SettingsFormat.time(from: time))
        dismiss()
    }
}
