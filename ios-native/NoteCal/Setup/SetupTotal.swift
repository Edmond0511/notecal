import SwiftUI

/// The solid calories inside the ring.
struct SetupTotal: View {
    let calories: Int
    let unit: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    var body: some View {
        GeometryReader { proxy in
            let scale = DotField.scale(in: proxy.size)
            VStack(spacing: 0) {
                Text(verbatim: "\(calories)")
                    .font(.system(size: 84 * scale, weight: .bold))
                    .tracking(-2.5 * scale)
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(calories)))
                    .padding(.vertical, -8 * scale)
                Text(unit)
                    .contentTransition(.opacity)
                    .foregroundStyle(.secondary)
                    .dynamicTypeSize(...(scale < 0.6 ? DynamicTypeSize.large : .accessibility1))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.3)
            .frame(width: 224 * scale)
            // The number and its unit move as one when the ring gets smaller.
            .geometryGroup()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: 6 * scale)
        }
        .opacity(isShown ? 1 : 0)
        .scaleEffect(isShown || reduceMotion ? 1 : 1.15)
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .smooth(duration: 0.45).delay(0.25), value: isShown)
        .onAppear { isShown = true }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "\(calories) \(unit.replacing("cal ", with: "calories "))"))
    }
}
