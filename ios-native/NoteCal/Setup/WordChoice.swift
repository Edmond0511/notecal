import SwiftUI

struct WordChoice<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                if option.value != options.first?.value { Spacer(minLength: 4) }
                word(option.title, isSelected: option.value == selection) { selection = option.value }
            }
        }
        // Larger words would shrink to fit by different amounts.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(reduceMotion ? nil : .interpolatingSpring(stiffness: 260, damping: 22), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func word(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.title.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) {
                    Capsule().frame(height: 4).scaleEffect(x: isSelected ? 1 : 0).padding(.bottom, 6)
                }
                .padding(.horizontal, 6)
                .frame(minWidth: 44, minHeight: 60)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isSelected ? 1 : 0.6)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    @Previewable @State var goal: String?
    WordChoice(options: ["Lose", "Maintain", "Gain"].map { ($0, $0) }, selection: $goal).padding(.horizontal, 22)
}
