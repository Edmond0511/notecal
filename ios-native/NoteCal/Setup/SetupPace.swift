import NoteCalKit
import SwiftUI

/// How far the goal weight is and how fast it goes. Scrolls only when the largest text sizes leave too little room.
struct SetupPace: View {
    let data: OnboardingData

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        // Fits the whole pace warning on a small phone.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var content: some View {
        VStack(spacing: 0) {
            Text(data.weightToGo).font(.title3.bold())
            if let detail = data.paceText { Text(detail).foregroundStyle(.secondary) }
        }
        .monospacedDigit()
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .dotRoom("pace", dim: 0)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28)
        .accessibilityElement(children: .combine)
        // Lets a drag reach the ruler behind.
        .allowsHitTesting(false)
    }
}
