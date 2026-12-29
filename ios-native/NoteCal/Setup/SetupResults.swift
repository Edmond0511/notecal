import NoteCalKit
import SwiftUI

struct SetupResults: View {
    let goals: UserGoals
    let path: GoalPath?
    /// Leaves more room for the ring on a small phone.
    let isTight: Bool
    let explain: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isShown = false

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .onAppear { isShown = true }
    }

    private var content: some View {
        VStack(spacing: isTight ? 12 : 28) {
            let columns = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 0))
            columns {
                arriving(macro("Protein", goals.targetProtein, .protein), after: 0)
                arriving(macro("Fat", goals.targetFat, .fat), after: 0.08)
                arriving(macro("Carbs", goals.targetCarbs, .carbs), after: 0.16)
            }
            if let path { arriving(SetupPath(path: path), after: 0.24).padding(.horizontal, 12) }
            arriving(explainButton, after: 0.32)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.top, isTight ? 12 : 20)
    }

    private var explainButton: some View {
        Button(action: explain) {
            HStack(spacing: 6) {
                Text("How we got this")
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .font(.body.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func macro(_ title: String, _ grams: Double, _ nutrient: ItemMath.Nutrient) -> some View {
        VStack(spacing: 2) {
            NutrientIcon(nutrient, size: 28)
            Text("\(Int(grams))g").font(.title.bold()).monospacedDigit()
            Text(title).font(.subheadline).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(Int(grams)) grams")
    }

    private func arriving(_ content: some View, after delay: Double) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 14)
            .animation(reduceMotion ? .easeInOut(duration: 0.25) : .smooth(duration: 0.55).delay(delay), value: isShown)
    }
}

/// Today's weight, a dotted way up, down or straight on, and the goal.
private struct SetupPath: View {
    let path: GoalPath

    var body: some View {
        HStack(spacing: 12) {
            end(path.start, "Today", .leading)
            Canvas { context, size in
                let inset = 8.0, low = size.height - inset, high = inset, middle = size.height / 2
                let from = CGPoint(x: inset, y: path.date == nil ? middle : path.isGain ? low : high)
                let to = CGPoint(x: size.width - inset, y: path.date == nil ? middle : path.isGain ? high : low)
                var line = Path()
                line.move(to: from)
                line.addCurve(to: to, control1: CGPoint(x: size.width * 0.4, y: from.y), control2: CGPoint(x: size.width * 0.6, y: to.y))
                context.stroke(line, with: .style(.primary.opacity(0.45)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [0, 8.6]))
                func circle(_ center: CGPoint, _ radius: Double) -> Path { Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)) }
                context.fill(circle(from, 5.25), with: .style(.primary))
                context.fill(circle(from, 2.75), with: .color(Color(.systemGroupedBackground)))
                context.fill(circle(to, 5.5), with: .style(.primary))
            }
            .frame(maxWidth: 180)
            .frame(height: 50)
            .frame(maxWidth: .infinity)
            end(path.end, path.date.map { "By \($0)" } ?? "Steady", .trailing)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement()
        .accessibilityLabel(path.date.map { "\(path.start) today, \(path.end) by \($0)" } ?? "\(path.start), holding steady")
    }

    private func end(_ weight: String, _ day: String, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(weight).font(.title3.bold()).monospacedDigit()
            Text(day).font(.subheadline).foregroundStyle(.secondary)
        }
        .fixedSize()
    }
}
