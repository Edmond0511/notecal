import NoteCalKit
import SwiftUI

/// The onboarding questions again, starting from the current goals.
struct GoalsSetupView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flow: OnboardingFlow
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(goals: UserGoals?, units: UnitSystem) {
        let data = goals.map { OnboardingData(goals: $0, units: units) } ?? OnboardingData(heightUnit: units, weightUnit: units)
        _flow = State(initialValue: OnboardingFlow(data: data, skipping: [.health, .ready]))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let heading = flow.step.heading {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(heading.title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                            Text(heading.subtitle).foregroundStyle(.secondary)
                        }
                    }
                    stepContent
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            .id(flow.step)
            .transition(.opacity)
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { OnboardingProgress(index: flow.visibleIndex, count: flow.visibleCount) }
                ToolbarItem(placement: .cancellationAction) {
                    if flow.step == .sex {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    } else if flow.step != .generating {
                        Button("Back", systemImage: "chevron.backward") { move { $0.goBack() } }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { if flow.step != .generating { continueButton } }
        }
        .tint(.onboardingAccent)
        .settingsErrorAlert($errorMessage)
    }

    @ViewBuilder private var stepContent: some View {
        switch flow.step {
        case .sex: SexStep(sex: $flow.data.sex)
        case .age: AgeStep(age: $flow.data.age)
        case .body: BodyStep(data: $flow.data)
        case .activity: ActivityStep(activity: $flow.data.activity)
        case .goal: GoalStep(goal: $flow.data.goal)
        case .weightTarget: WeightTargetStep(data: $flow.data)
        case .macros: MacrosStep(data: $flow.data)
        case .health, .ready: EmptyView()
        case .generating: if let goals { GeneratingStep(goals: goals) { if flow.step == .generating { move { $0.advance() } } } }
        case .targets: if let goals { TargetsStep(goals: goals, data: flow.data) }
        }
    }

    private var goals: UserGoals? { flow.data.goalsInput.map { GoalsCalculator.calculateGoals($0, now: .now) } }

    private var continueButton: some View {
        Button {
            if flow.step == .targets { save() } else { move { $0.advance() } }
        } label: {
            Text(flow.step == .targets ? "Save Goals" : flow.step.buttonTitle).font(.headline).frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(!flow.canAdvance || isSaving)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Color(.systemGroupedBackground))
    }

    private func move(_ change: (inout OnboardingFlow) -> Void) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { change(&flow) }
    }

    private func save() {
        guard let goals, let goalsStore = GoalsStore(session: session), let settingsStore = SettingsStore(session: session) else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await goalsStore.setGoals(goals)
                try await settingsStore.setPreferredUnits(flow.data.weightUnit)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
