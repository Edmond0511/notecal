import NoteCalKit
import SwiftUI

struct NutritionTargetsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var goals: UserGoals
    @State private var draft: NutritionTargetsDraft
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var saved = false

    init(goals: UserGoals) {
        _goals = State(initialValue: goals)
        _draft = State(initialValue: NutritionTargetsDraft(goals: goals))
    }

    var body: some View {
        Form {
            Section("Other Nutrients") {
                ForEach(NutrientTarget.optional, id: \.self) { target in
                    Toggle(target.label, isOn: Binding { draft.enabled.contains(target) } set: { isOn in
                        if isOn { draft.enabled.insert(target) } else { draft.enabled.remove(target) }
                    })
                }
            }
            if draft.enabled.contains(.water) { waterTip }
            Section {
                ForEach(NutrientTarget.allCases.filter { !NutrientTarget.optional.contains($0) || draft.enabled.contains($0) }, id: \.self, content: row)
            } header: {
                HStack {
                    Text("Daily Targets")
                    Spacer()
                    if draft.isModified {
                        Button("Reset", systemImage: "arrow.clockwise") { draft.reset() }.font(.footnote).textCase(nil)
                    }
                }
            }
        }
        .animation(.default, value: draft.enabled)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Nutrition Targets")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: saved)
        .safeAreaBar(edge: .bottom) { if draft.hasChanges(from: goals) { saveButton } }
        .settingsErrorAlert($errorMessage)
    }

    private var saveButton: some View {
        Button(action: save) { Text("Save Goals").frame(maxWidth: .infinity) }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(isSaving)
            .padding()
    }

    private var waterTip: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("Track Water Intake").font(.headline)
                Text("Log water in your notes using any unit:").foregroundStyle(.secondary)
                Text("- water, 500ml\n- 1.5l water").font(.callout.monospaced())
                HStack {
                    ForEach(["L", "mL", "oz"], id: \.self) {
                        Text($0).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 4).background(.quaternary, in: .capsule)
                    }
                }
            }
            .font(.subheadline)
        }
    }

    private func row(_ target: NutrientTarget) -> some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField("0", text: $draft[target])
                    .keyboardType(target == .water ? .decimalPad : .numberPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .accessibilityLabel(target.label)
                Text(target.unit)
            }
        } label: {
            Label { Text(target.label) } icon: { NutrientIcon(target.nutrient) }
        }
    }

    private func save() {
        guard let store = GoalsStore(session: session) else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.setManualTargets(draft.manualTargets)
                saved = true
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

private extension NutrientTarget {
    var nutrient: ItemMath.Nutrient {
        switch self {
        case .kcal: .kcal
        case .protein: .protein
        case .fat: .fat
        case .carbs: .carbs
        case .fiber: .fiber
        case .sugar: .sugar
        case .sodium: .sodium
        case .potassium: .potassium
        case .water: .water
        }
    }
}
