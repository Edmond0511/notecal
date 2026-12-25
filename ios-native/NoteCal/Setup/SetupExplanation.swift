import NoteCalKit
import SwiftUI

/// The words of "How we got this". The ring above them belongs to `SetupView`.
struct SetupExplanation: View {
    let steps: [GoalStep]
    let index: Int
    let focus: AccessibilityFocusState<Int?>.Binding
    let textChange: AnyTransition
    let show: (Int?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(steps[index].title)
                            .font(.title.bold())
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityFocused(focus, equals: index)
                        ForEach(steps[index].paragraphs, id: \.self) { Text(LocalizedStringKey($0)) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.vertical, Self.fade)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Shows that there is more to read.
                .scrollIndicatorsFlash(onAppear: true)
                .id(index)
                .transition(textChange)
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
                }
            }
            HStack {
                SetupStepButton(title: index == 0 ? "Close the explanation" : "Previous step", symbol: "chevron.left") { show(index == 0 ? nil : index - 1) }
                Text("\(index + 1) of \(steps.count)")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Step \(index + 1) of \(steps.count)")
                SetupStepButton(title: "Next step", symbol: "chevron.right") { show(index + 1) }
                    .opacity(index == steps.count - 1 ? 0 : 1)
                    .disabled(index == steps.count - 1)
                    .accessibilityHidden(index == steps.count - 1)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.horizontal, 28)
            .padding(.vertical, 6)
        }
    }

    private static let fade = 12.0
}
