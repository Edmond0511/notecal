import NoteCalKit
import SwiftUI

struct SetupMonths: View {
    @Binding var data: OnboardingData

    var body: some View {
        HStack {
            button("Fewer months", "minus", by: -1)
            Text("\(data.timelineMonths) \(data.timelineMonths == 1 ? "month" : "months"), \(data.targetDate(from: .now))")
                .font(.title3.bold())
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .dotRoom("months", dim: 0)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
            button("More months", "plus", by: 1)
        }
        // Two buttons leave no room for the very largest text.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sensoryFeedback(.selection, trigger: data.timelineMonths)
    }

    private func button(_ title: String, _ symbol: String, by step: Int) -> some View {
        SetupStepButton(title: title, symbol: symbol) { data.timelineMonths += step }
            .disabled(!OnboardingData.timelineMonthRange.contains(data.timelineMonths + step))
            .accessibilityValue("\(data.timelineMonths) months")
    }
}
