import SwiftUI

extension View {
    /// A soft fade that sweeps across the text once per `period` seconds; nil leaves the text still.
    /// It dims the letters, because a highlight painted over them leaves an outline at their edges.
    func shimmering(_ period: Double?, delay: Double = 0) -> some View {
        mask {
            if let period {
                TimelineView(.animation) { timeline in
                    let x = (timeline.date.timeIntervalSinceReferenceDate - delay).truncatingRemainder(dividingBy: period) / period * 2.2 - 1.1
                    LinearGradient(colors: [.black, .black.opacity(0.3), .black],
                                   startPoint: UnitPoint(x: x, y: 0.5), endPoint: UnitPoint(x: x + 0.8, y: 0.5))
                }
            } else {
                Color.black
            }
        }
    }

    /// Grey, shimmering shapes in place of content that is loading.
    func skeleton() -> some View { modifier(Skeleton()) }
}

private struct Skeleton: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.foregroundStyle(Color.primary.opacity(0.14)).shimmering(reduceMotion ? nil : 1.1)
    }
}
