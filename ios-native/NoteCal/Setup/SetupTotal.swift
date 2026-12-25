import NoteCalKit
import SwiftUI

/// The solid calories inside the ring. They shrink from the size of the dots that spelled them.
struct SetupTotal: View {
    let calories: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    var body: some View {
        GeometryReader { proxy in
            // The same scale as `DotField`, whose frame is 28 pt taller.
            let scale = min(proxy.size.width / 402, (proxy.size.height + 28) / 420)
            ZStack {
                Text(verbatim: "\(calories)")
                    .font(.system(size: 72 * scale, weight: .bold))
                    .monospacedDigit()
                    .opacity(isShown ? 1 : 0)
                    .animation(fade(after: 0.2, for: 0.26), value: isShown)
                    .scaleEffect(isShown || reduceMotion ? 1 : dotSizeRatio)
                    .animation(.easeInOut(duration: 0.72), value: isShown)
                Text("cal a day")
                    .foregroundStyle(.secondary)
                    .opacity(isShown ? 1 : 0)
                    .animation(fade(after: 0.5, for: 0.35), value: isShown)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .frame(maxWidth: 160 * scale)
                    .offset(y: 49 * scale)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.3)
            .frame(width: 200 * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { isShown = true }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "\(calories) calories a day"))
        .accessibilityAddTraits(.isHeader)
        .transition(.asymmetric(insertion: .identity, removal: .opacity))
    }

    private var dotSizeRatio: Double {
        (DotShape.number("\(calories)").layout().digitHeight ?? 0) / UIFont.systemFont(ofSize: 72, weight: .bold).capHeight
    }

    private func fade(after delay: Double, for duration: Double) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.25) : .easeInOut(duration: duration).delay(delay)
    }
}
