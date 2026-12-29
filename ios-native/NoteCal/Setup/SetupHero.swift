import NoteCalKit
import SwiftUI

/// The answer of a step, large and solid in front of the dots.
struct SetupHero: View {
    let step: SetupStep
    @Binding var data: OnboardingData

    @ScaledMetric(relativeTo: .largeTitle) private var nameSize = 40

    var body: some View {
        Group {
            switch step {
            case .sex:
                if let sex = data.sex {
                    SexSymbol(sex: sex)
                        .stroke(style: StrokeStyle(lineWidth: 15, lineCap: .round, lineJoin: .round))
                        .frame(width: 100, height: 118)
                        .dotRoom("symbol", dim: 0.2)
                        .id(sex)
                        .transition(.blurReplace)
                }
            case .age: number(unit: Text("years old").font(.title3.bold()))
            case .height: number(unit: unitMenu($data.heightUnit, imperial: ("ft, in", "Feet and inches"), metric: ("cm", "Centimeters")))
            case .weight: number(unit: unitMenu($data.weightUnit, imperial: ("lbs", "Pounds"), metric: ("kg", "Kilograms")))
            case .target: number(unit: Text(data.weightUnitLabel).font(.title3.bold()))
            case .activity: activity
            case .goal, .health, .loading, .results: EmptyView()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func number(unit: some View) -> some View {
        SetupNumber(text: data.rulerText(for: step), size: 116)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            // Hangs below, so the number stays in the middle.
            .overlay(alignment: .bottom) {
                unit
                    .frame(minWidth: 88, minHeight: 44)
                    .dotRoom("unit", dim: 0.05, inset: CGSize(width: -8, height: 4))
                    .fixedSize()
                    .alignmentGuide(.bottom) { $0[.top] + 14 }
            }
    }

    private var activity: some View {
        VStack(spacing: 4) {
            Text(data.activityTitle)
                .font(.system(size: nameSize, weight: .bold))
                .tracking(-0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .dotRoom("name", dim: 0.08)
            Text(data.activityDetail)
                .font(.title3)
                .foregroundStyle(.secondary)
                .dotRoom("detail", dim: 0)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .id(data.activityTitle)
        .transition(.blurReplace)
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }

    private func unitMenu(_ unit: Binding<UnitSystem>, imperial: (short: String, name: String), metric: (short: String, name: String)) -> some View {
        Menu {
            Picker("Unit", selection: unit) {
                Text(imperial.name).tag(UnitSystem.imperial)
                Text(metric.name).tag(UnitSystem.metric)
            }
        } label: {
            HStack(spacing: 4) {
                Text(unit.wrappedValue == .imperial ? imperial.short : metric.short).font(.title3.bold())
                Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(.secondary)
            }
            .frame(minWidth: 88, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Unit")
        .accessibilityValue(unit.wrappedValue == .imperial ? imperial.name : metric.name)
        .sensoryFeedback(.selection, trigger: unit.wrappedValue)
    }
}

struct SetupNumber: View {
    let text: String
    let size: Double

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: .bold))
            .tracking(-0.035 * size)
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(text) ?? 0))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .dotRoom("number", dim: 0.2, inset: CGSize(width: -8, height: size * 0.15))
            .padding(.horizontal, 20)
    }
}

private struct SexSymbol: Shape {
    let sex: Sex

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func circle(_ x: Double, _ y: Double, _ radius: Double) {
            path.addEllipse(in: CGRect(x: rect.minX + x - radius, y: rect.minY + y - radius, width: radius * 2, height: radius * 2))
        }
        func line(_ points: (Double, Double)...) {
            path.addLines(points.map { CGPoint(x: rect.minX + $0.0, y: rect.minY + $0.1) })
        }
        switch sex {
        case .female:
            circle(50, 33, 29)
            line((50, 62), (50, 114))
            line((27, 91), (73, 91))
        case .male:
            circle(40, 79, 31)
            line((63, 57), (96, 24))
            line((66, 21), (99, 21), (99, 54))
        case .other: circle(50, 60, 33)
        }
        return path
    }
}
