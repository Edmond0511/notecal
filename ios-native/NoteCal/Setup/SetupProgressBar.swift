import SwiftUI

struct SetupProgressBar: View {
    let progress: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule()
            .fill(.primary.opacity(0.08))
            .overlay(alignment: .leading) { Capsule().fill(.primary).frame(width: 120 * progress) }
            .clipShape(.capsule)
            .frame(width: 120, height: 6)
            .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: progress)
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

#Preview {
    @Previewable @State var progress = 0.4
    VStack(spacing: 24) {
        SetupProgressBar(progress: progress)
        Button("Next") { progress = progress < 1 ? progress + 0.2 : 0 }
    }
}
