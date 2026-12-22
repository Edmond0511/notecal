import NoteCalKit
import SwiftUI

struct OnboardingView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.showSignIn) private var showSignIn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flow = OnboardingFlow()
    @State private var isForward = true
    @State private var isSaving = false
    @State private var saveFailed = false
    @State private var continueTaps = 0

    private var isSignedIn: Bool { session.user != nil }

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                page.id(flow.step).transition(slide)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .safeAreaBar(edge: .bottom) { if flow.step != .generating { continueButton } }
        .background(Color(.systemGroupedBackground))
        .navigationBarBackButtonHidden()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: loadUnits)
        .alert("Could not save your goals", isPresented: $saveFailed) {} message: { Text("Please try again.") }
        .sensoryFeedback(.impact(weight: .light), trigger: continueTaps)
    }

    private var header: some View {
        OnboardingProgress(index: flow.visibleIndex, count: flow.visibleCount)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(alignment: .leading) {
                if flow.step != .generating, flow.step != .sex || !isSignedIn {
                    Button("Back", systemImage: "chevron.backward", action: goBack)
                        .labelStyle(.iconOnly)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                }
            }
            .padding(.horizontal)
            .readableWidth()
    }

    private var page: some View {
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
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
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
        case .health: HealthConnectStep()
        case .ready: ReadyStep()
        case .generating: if let goals { GeneratingStep(goals: goals) { advance(from: .generating) } }
        case .targets: if let goals { TargetsStep(goals: goals, data: flow.data) }
        }
    }

    private var goals: UserGoals? { flow.data.goalsInput.map { GoalsCalculator.calculateGoals($0, now: .now) } }

    private var continueButton: some View {
        Button {
            continueTaps += 1
            if flow.step == .targets { finish() } else { advance(from: flow.step) }
        } label: {
            Text(flow.step.buttonTitle).font(.headline).frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(!flow.canAdvance || isSaving)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .readableWidth()
    }

    private var slide: AnyTransition {
        reduceMotion ? .identity : .asymmetric(insertion: .move(edge: isForward ? .trailing : .leading),
                                               removal: .move(edge: isForward ? .leading : .trailing))
    }

    private func advance(from step: OnboardingStep) { move(from: step, forward: true) { $0.advance() } }

    private func goBack() {
        if flow.step == .sex { dismiss() } else { move(from: flow.step, forward: false) { $0.goBack() } }
    }

    private func move(from step: OnboardingStep, forward: Bool, _ change: @escaping (inout OnboardingFlow) -> Void) {
        isForward = forward
        // The outgoing page must render with the new direction before it is removed.
        Task {
            guard flow.step == step else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) { change(&flow) }
        }
    }

    private func finish() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                guard let store = OnboardingStore(session: session) else { return saveFailed = true }
                let needsSignIn = try await store.finish(flow.data)
                // Saving the goals replaces this view with Home, so a `.sensoryFeedback` here would not play.
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                if needsSignIn { showSignIn() }
            } catch {
                saveFailed = true
            }
        }
    }

    private func loadUnits() {
        guard flow == OnboardingFlow(), let units = try? SettingsStore(session: session)?.current().preferredUnits else { return }
        (flow.data.heightUnit, flow.data.weightUnit) = (units, units)
    }
}

extension OnboardingStep {
    var heading: (title: String, subtitle: String)? {
        switch self {
        case .sex: ("Choose your gender", "Used to estimate calories")
        case .age: ("Enter your age", "Helps tune your daily target")
        case .body: ("Enter your height and weight", "Use the units you prefer")
        case .activity: ("How active are you?", "Helps us estimate your daily calorie burn")
        case .goal: ("What's your goal?", "We'll set a sustainable deficit/surplus")
        case .weightTarget: ("Pick your target weight", "And when you want to reach it")
        case .macros: ("Macro preferences", "Tune your protein and carb split")
        case .health: ("Connect to Apple Health", "Sync meals and weight with the Health app")
        case .ready, .generating: nil
        case .targets: ("Your daily targets", "Personalized to your body and goal")
        }
    }

    var buttonTitle: String {
        switch self {
        case .macros: "See my targets"
        case .targets: "Start tracking"
        default: "Continue"
        }
    }
}
