import NoteCalKit
import SwiftUI

struct SexStep: View {
    @Binding var sex: Sex?

    var body: some View {
        VStack(spacing: 12) {
            OptionCard(title: "Female", isSelected: sex == .female) { sex = .female }
            OptionCard(title: "Male", isSelected: sex == .male) { sex = .male }
            OptionCard(title: "Other", isSelected: sex == .other) { sex = .other }
        }
    }
}

struct AgeStep: View {
    private static let calendar = Calendar(identifier: .gregorian)
    private static let today = { calendar.startOfDay(for: .now) }

    @Binding var age: Int?
    @State private var birthDate: Date

    init(age: Binding<Int?>) {
        _age = age
        _birthDate = State(initialValue: Self.birthDate(age: age.wrappedValue ?? 25))
    }

    var body: some View {
        // RN also leaves the age unanswered until the wheel moves.
        DatePicker("Date of birth", selection: Binding(get: { birthDate }, set: { select($0) }),
                   in: Self.birthDate(age: 100)...Self.birthDate(age: 13), displayedComponents: .date)
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .onboardingCard()
    }

    /// Not `onChange`, which misses a wheel that settles while the page slides away.
    private func select(_ date: Date) {
        birthDate = date
        age = Self.calendar.dateComponents([.year], from: date, to: Self.today()).year
    }

    private static func birthDate(age: Int) -> Date { calendar.date(byAdding: .year, value: -age, to: today())! }
}

struct BodyStep: View {
    @Binding var data: OnboardingData
    @State private var draft: BodyDraft

    init(data: Binding<OnboardingData>) {
        _data = data
        _draft = State(initialValue: BodyDraft(data.wrappedValue))
    }

    var body: some View {
        VStack(spacing: 12) {
            row("Height", units: $data.heightUnit, labels: ("cm", "ft")) {
                if data.heightUnit == .metric {
                    field("Height", "cm", \.cm)
                } else {
                    field("Feet", "ft", \.feet)
                    field("Inches", "in", \.inches)
                }
            }
            row("Weight", units: $data.weightUnit, labels: ("kg", "lb")) {
                field("Weight", data.weightUnit == .metric ? "kg" : "lb", \.weight)
            }
        }
        .onChange(of: data.heightUnit) {
            let fresh = BodyDraft(data)
            (draft.cm, draft.feet, draft.inches) = (fresh.cm, fresh.feet, fresh.inches)
        }
        .onChange(of: data.weightUnit) { draft.weight = BodyDraft(data).weight }
    }

    private func row(_ title: String, units: Binding<UnitSystem>, labels: (String, String), @ViewBuilder fields: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                fields()
                Picker("\(title) unit", selection: units) {
                    Text(labels.0).tag(UnitSystem.metric)
                    Text(labels.1).tag(UnitSystem.imperial)
                }
                .pickerStyle(.segmented)
                .frame(width: 110)
                .sensoryFeedback(.selection, trigger: units.wrappedValue)
            }
        }
        .onboardingCard()
    }

    private func field(_ label: String, _ unit: String, _ path: WritableKeyPath<BodyDraft, String>) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            TextField("0", text: Binding { draft[keyPath: path] } set: { edit(path, $0) })
                .keyboardType(.numberPad)
                .font(.title.weight(.semibold).monospacedDigit())
                .accessibilityLabel(label)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func edit(_ path: WritableKeyPath<BodyDraft, String>, _ text: String) {
        // SwiftUI also writes the unchanged text back when the focus moves, which would round a converted value.
        guard draft[keyPath: path] != text else { return }
        draft[keyPath: path] = text
        if path == \.weight {
            data.weightKg = draft.weightKg(data.weightUnit)
        } else {
            data.heightCm = draft.heightCm(data.heightUnit)
        }
    }
}

struct ActivityStep: View {
    @Binding var activity: ActivityLevel?

    var body: some View {
        VStack(spacing: 12) {
            card(.sedentary, "Sedentary", "Desk job, mostly sitting", "chair")
            card(.light, "Lightly active", "1–3 light workouts a week", "figure.walk")
            card(.moderate, "Moderately active", "3–5 workouts a week", "bicycle")
            card(.active, "Very active", "6+ workouts or physical job", "figure.run")
            card(.extra_active, "Extra active", "Athletic training daily", "dumbbell")
        }
    }

    private func card(_ value: ActivityLevel, _ title: String, _ subtitle: String, _ symbol: String) -> some View {
        OptionCard(title: title, subtitle: subtitle, symbol: symbol, isSelected: activity == value) { activity = value }
    }
}

struct GoalStep: View {
    @Binding var goal: GoalType?

    var body: some View {
        VStack(spacing: 12) {
            card(.lose, "Lose Weight", "Calorie deficit to lose weight", "arrow.down.right")
            card(.maintain, "Maintain", "Keep current weight", "minus")
            card(.gain, "Gain Weight", "Calorie surplus to build muscle", "arrow.up.right")
        }
    }

    private func card(_ value: GoalType, _ title: String, _ subtitle: String, _ symbol: String) -> some View {
        OptionCard(title: title, subtitle: subtitle, symbol: symbol, isSelected: goal == value) { goal = value }
    }
}
