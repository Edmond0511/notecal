import NoteCalKit
import SwiftUI

/// Labels around the row of balls: today, the last day, and the weeks between.
struct SetupCourse: View {
    let course: GoalStep.Course

    var body: some View {
        GeometryReader { proxy in
            // The same scale as `DotField`, whose frame is 28 pt taller.
            let scale = min(proxy.size.width / 402, (proxy.size.height + 28) / 420)
            let reach = DotShape.courseReach, side = proxy.size.width / 2 - (reach.x + 15) * scale
            // The labels stand above the high end and below the low end.
            let high = proxy.size.height / 2 - (reach.y + 24) * scale, low = proxy.size.height / 2 + (reach.y + 24) * scale
            ZStack {
                label(course.start, "Today", .leading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: course.isGain ? .topLeading : .bottomLeading)
                    .padding(course.isGain ? .top : .bottom, course.isGain ? low : proxy.size.height - high)
                label(course.end, course.date, .trailing)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: course.isGain ? .bottomTrailing : .topTrailing)
                    .padding(course.isGain ? .bottom : .top, course.isGain ? proxy.size.height - high : low)
                VStack(spacing: 0) {
                    Text("\(course.weeks)").font(.system(size: 60 * scale, weight: .bold)).monospacedDigit()
                    Text(course.weeks == 1 ? "week" : "weeks").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: course.isGain ? .topLeading : .topTrailing)
            }
            .padding(.horizontal, side)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement()
        .accessibilityLabel("\(course.start) today, \(course.end) on \(course.date), \(course.weeks) \(course.weeks == 1 ? "week" : "weeks")")
    }

    private func label(_ weight: String, _ day: String, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(weight).font(.title3.weight(.semibold))
            Text(day).foregroundStyle(.secondary)
        }
    }
}
