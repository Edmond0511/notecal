import NoteCalKit
import SwiftUI

struct PersonalInfoView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    private let goals: UserGoals
    private let profile: UserProfile?

    @State private var draft: PersonalInfoDraft
    @State private var asksForTarget = false
    @State private var newTarget: WeightTargetUpdate?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var saved = false

    init(goals: UserGoals, settings: AppSettings) {
        (self.goals, profile) = (goals, settings.profile)
        _draft = State(initialValue: PersonalInfoDraft(goals: goals, profile: settings.profile, units: settings.preferredUnits))
    }

    private var hasChanges: Bool { draft.hasNameChanges(from: profile) || draft.hasMetricChanges(from: goals) }

    var body: some View {
        Form {
            Section("Profile") {
                nameField("First Name", $draft.firstName).textContentType(.givenName)
                nameField("Last Name", $draft.lastName).textContentType(.familyName)
            }
            Section("Metrics") {
                LabeledContent("Age") { number($draft.age, placeholder: "13-100", unit: "years", keyboard: .numberPad) }
                Picker("Sex", selection: $draft.sex) {
                    Text("Male").tag(Sex.male)
                    Text("Female").tag(Sex.female)
                    Text("Other").tag(Sex.other)
                }
                LabeledContent("Height") {
                    HStack(spacing: 4) {
                        if draft.heightUnit == .imperial {
                            number($draft.feet, placeholder: "5", unit: "ft", keyboard: .numberPad).accessibilityLabel("Feet")
                            number($draft.inches, placeholder: "10", keyboard: .numberPad).fixedSize().accessibilityLabel("Inches")
                        } else {
                            number($draft.cm, placeholder: "170").accessibilityLabel("Height")
                        }
                        unitMenu("Height unit", $draft.heightUnit, shown: draft.heightUnit == .imperial ? "in" : "cm", "cm", "ft / in")
                    }
                }
                LabeledContent("Weight") {
                    HStack(spacing: 4) {
                        number($draft.weight, placeholder: draft.weightUnit == .imperial ? "150" : "70").accessibilityLabel("Weight")
                        unitMenu("Weight unit", $draft.weightUnit, shown: WeightFormat.unit(draft.weightUnit), "kg", "lbs")
                    }
                }
            }
            BmiSection(bmi: draft.bmi, age: draft.ageYears, heightCm: draft.heightCm, units: draft.weightUnit)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Personal Info")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: saved)
        .sensoryFeedback(.selection, trigger: [draft.heightUnit, draft.weightUnit])
        .sensoryFeedback(.selection, trigger: draft.sex)
        .safeAreaBar(edge: .bottom) { if hasChanges { saveButton } }
        .alert("Update your target weight?", isPresented: $asksForTarget) {
            Button("Cancel", role: .cancel) {}
            Button("Update Target") { newTarget = WeightTargetUpdate(data: updatedData) }
        } message: {
            Text("This weight is already at or past your target of \(WeightFormat.text(goals.targetWeightKg ?? 0, draft.weightUnit)) \(WeightFormat.unit(draft.weightUnit)). Pick a new target to keep your calories on track, or change your goal in Goals Setup.")
        }
        .sheet(item: $newTarget) { update in
            NewWeightTargetView(data: update.data) { save(weightTarget: $0) }
        }
        .settingsErrorAlert($errorMessage)
    }

    private var saveButton: some View {
        VStack(spacing: 8) {
            if let error = draft.validationError { Text(error).font(.footnote).foregroundStyle(.red) }
            Button(action: saveTapped) { Text("Save").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(draft.validationError != nil || isSaving)
        }
        .padding()
    }

    private func nameField(_ title: String, _ text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField("Add", text: text)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.secondary)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .onChange(of: text.wrappedValue) { _, name in
                    if name.count > PersonalInfoDraft.maxNameLength { text.wrappedValue = String(name.prefix(PersonalInfoDraft.maxNameLength)) }
                }
        }
    }

    private func number(_ text: Binding<String>, placeholder: String, unit: String? = nil, keyboard: UIKeyboardType = .decimalPad) -> some View {
        HStack(spacing: 4) {
            TextField(placeholder, text: text).keyboardType(keyboard).multilineTextAlignment(.trailing).monospacedDigit()
            if let unit { Text(unit) }
        }
        .foregroundStyle(.secondary)
    }

    private func unitMenu(_ title: String, _ selection: Binding<UnitSystem>, shown: String, _ metric: String, _ imperial: String) -> some View {
        Menu {
            Picker(title, selection: selection) {
                Text(metric).tag(UnitSystem.metric)
                Text(imperial).tag(UnitSystem.imperial)
            }
        } label: {
            HStack(spacing: 4) {
                Text(shown)
                Image(systemName: "chevron.up.chevron.down").font(.footnote)
            }
            .foregroundStyle(.secondary)
            .fixedSize()
            .frame(minHeight: 44)
            .contentShape(Rectangle().inset(by: -6))
        }
        .padding(.vertical, -11)
        .accessibilityLabel(title)
        .accessibilityValue(shown)
    }

    /// The goals as they would be after saving this form.
    private var updatedData: OnboardingData {
        var data = OnboardingData(goals: goals, units: draft.weightUnit)
        (data.sex, data.age, data.heightCm, data.weightKg) = (draft.sex, draft.ageYears, draft.heightCm, draft.weightKg)
        data.seedWeightTarget()
        return data
    }

    private func saveTapped() {
        var data = OnboardingData(goals: goals, units: draft.weightUnit)
        data.weightKg = draft.weightKg
        if draft.hasMetricChanges(from: goals), data.hasReachedWeightTarget { asksForTarget = true } else { save() }
    }

    private func save(weightTarget: (kg: Double, weeks: Double)? = nil) {
        guard let goalsStore = GoalsStore(session: session), let settingsStore = SettingsStore(session: session),
              let heightCm = draft.heightCm, let weightKg = draft.weightKg else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try settingsStore.setProfile(firstName: draft.firstName, lastName: draft.lastName)
                try await goalsStore.updateProfile(sex: draft.sex, age: Double(draft.ageYears), heightCm: heightCm, weightKg: weightKg,
                                                   weightTarget: weightTarget)
                saved = true
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

private struct WeightTargetUpdate: Identifiable {
    let id = UUID()
    let data: OnboardingData
}

private struct NewWeightTargetView: View {
    @State var data: OnboardingData
    let onSave: ((kg: Double, weeks: Double)) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { WeightTargetStep(data: $data).padding(24) }
                .background(Color(.systemGroupedBackground))
                .navigationTitle("Target Weight")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            guard let kg = data.targetWeightKg, let weeks = data.timelineWeeks else { return }
                            onSave((kg, weeks))
                            dismiss()
                        }
                        .disabled(data.hasReachedWeightTarget)
                    }
                }
        }
    }
}
