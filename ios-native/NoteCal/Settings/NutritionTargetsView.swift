import NoteCalKit
import SwiftUI

struct NutritionTargetsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft: NutritionTargetsDraft
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(goals: UserGoals) { _draft = State(initialValue: NutritionTargetsDraft(goals: goals)) }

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
        .safeAreaInset(edge: .bottom) {
            Button(action: save) { Text("Save Goals").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isSaving)
                .padding()
                .background(.bar)
        }
        .settingsErrorAlert($errorMessage)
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
            Label { Text(target.label) } icon: { Image(systemName: target.symbol).foregroundStyle(target.color) }
        }
    }

    private func save() {
        guard let store = GoalsStore(session: session) else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.setManualTargets(draft.manualTargets)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

private extension NutrientTarget {
    var symbol: String {
        switch self {
        case .kcal: "flame.fill"
        case .protein: "fish.fill"
        case .fat: "drop.fill"
        case .carbs: "leaf.fill"
        case .fiber: "tree.fill"
        case .sugar: "cube.fill"
        case .sodium: "square.stack.3d.up.fill"
        case .potassium: "bolt.fill"
        case .water: "waterbottle.fill"
        }
    }

    var color: Color {
        switch self {
        case .kcal: .onboardingCalories
        case .protein: .onboardingProtein
        case .fat: .onboardingFat
        case .carbs: .onboardingCarbs
        case .fiber: .brown
        case .sugar: .pink
        case .sodium: .indigo
        case .potassium: .green
        case .water: .cyan
        }
    }
}
