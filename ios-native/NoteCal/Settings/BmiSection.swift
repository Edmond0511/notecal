import NoteCalKit
import SwiftUI

struct BmiSection: View {
    /// Nil while the height or weight is missing.
    let bmi: Double?
    let age: Int
    let heightCm: Double?
    let units: UnitSystem
    @State private var showsInfo = false

    private var category: BmiScale.Category? { age < BmiScale.adultAge ? nil : bmi.map(BmiScale.Category.init(bmi:)) }

    var body: some View {
        Section {
            VStack(spacing: 8) {
                BmiArc(bmi: bmi, category: category)
                Text(caption).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
        } header: {
            HStack {
                Text("Body Mass Index")
                Spacer()
                Button("About BMI", systemImage: "info.circle") { showsInfo = true }
                    .labelStyle(.iconOnly)
                    .font(.body)
                    .foregroundStyle(Color.secondary)
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(.rect)
                    .padding(.vertical, -12)
                    // On the section, it would apply to the header and the row, and the first tap would close it again.
                    .sheet(isPresented: $showsInfo) {
                        // The default background is glass at medium height and turns solid at large.
                        BmiInfoView().presentationDetents([.medium, .large]).presentationBackground(Color(.systemGroupedBackground))
                    }
            }
        }
    }

    private var caption: String {
        guard bmi != nil, let heightCm else { return "Add your height and weight." }
        guard category != nil else { return "Adult ranges start at age \(BmiScale.adultAge)." }
        let range = BmiScale.healthyWeight(heightCm: heightCm, units: units)
        return "Healthy weight for you: \(range.lowerBound) to \(range.upperBound) \(WeightFormat.unit(units))"
    }
}

private struct BmiArc: View {
    let bmi: Double?
    let category: BmiScale.Category?
    @ScaledMetric(relativeTo: .headline) private var scaledWidth = 208.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let lineWidth = 10.0

    private var width: Double { min(scaledWidth, 280) }

    var body: some View {
        ZStack(alignment: .bottom) {
            ForEach(BmiScale.Category.allCases, id: \.self) { zone in
                ArcSegment(start: BmiScale.position(zone.range.lowerBound), end: BmiScale.position(zone.range.upperBound), lineWidth: lineWidth)
                    .stroke(category == nil ? AnyShapeStyle(.quaternary) : AnyShapeStyle(zone.color), style: .init(lineWidth: lineWidth, lineCap: .round))
            }
            if let bmi, category != nil {
                Circle()
                    .fill(Color.primary)
                    .stroke(Color(.secondarySystemGroupedBackground), lineWidth: 4)
                    .frame(width: 18, height: 18)
                    .offset(x: (lineWidth - width) / 2)
                    .rotationEffect(.degrees(BmiScale.position(bmi) * 180))
                    .offset(y: 9)
            }
            VStack(spacing: 2) {
                Text(bmi.map { NumberFormat.toFixed($0, 1) } ?? "–")
                    .font(.system(size: 40, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: bmi ?? 0))
                if let category { Text(category.rawValue).font(.headline).foregroundStyle(category.color) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: width * 0.7)
        }
        .frame(width: width, height: width / 2)
        .padding(.bottom, lineWidth / 2)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: bmi)
    }
}

/// Part of a half circle, from 0 at the left end to 1 at the right.
private struct ArcSegment: Shape {
    let start: Double, end: Double, lineWidth: Double

    func path(in rect: CGRect) -> Path {
        let radius = (rect.width - lineWidth) / 2
        // The round caps reach past both ends, so pull them in to leave a gap.
        let gap = (lineWidth / 2 + 2) / (.pi * radius)
        let from = start == 0 ? 0 : start + gap, to = end == 1 ? 1 : end - gap
        return Path {
            $0.addArc(center: CGPoint(x: rect.midX, y: rect.maxY), radius: radius,
                      startAngle: .degrees(180 + from * 180), endAngle: .degrees(180 + to * 180), clockwise: false)
        }
    }
}

private extension BmiScale.Category {
    /// The nutrient icon colors, matching the calendar's status colors.
    var color: Color {
        switch self {
        case .underweight: Color(hex: 0x4FA6DC)
        case .normal: Color(hex: 0x4FB5A5)
        case .overweight: Color(hex: 0xF7A35C)
        case .obese: Color(hex: 0xF56F7C)
        }
    }

    var rangeText: String {
        switch self {
        case .underweight: "Below 18.5"
        case .normal: "18.5 – 24.9"
        case .overweight: "25 – 29.9"
        case .obese: "30 and above"
        }
    }
}

private struct BmiInfoView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Body Mass Index (BMI) compares your weight to your height. It gives a general idea of whether your weight is in a healthy range.")
                }
                Section {
                    ForEach(BmiScale.Category.allCases, id: \.self) { category in
                        LabeledContent { Text(category.rangeText) } label: {
                            Label { Text(category.rawValue) } icon: { Image(systemName: "circle.fill").font(.caption2).foregroundStyle(category.color) }
                        }
                    }
                } footer: {
                    Text("These ranges are for adults aged 20 and over. BMI does not distinguish between muscle and fat, and may not be accurate for athletes, older adults, or during pregnancy.")
                }
            }
            .navigationTitle("About BMI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
            }
        }
    }
}

#Preview {
    Form {
        ForEach([16, 22, 27.4, 41], id: \.self) { BmiSection(bmi: $0, age: 30, heightCm: 178, units: .metric) }
        BmiSection(bmi: 21, age: 16, heightCm: 178, units: .metric)
        BmiSection(bmi: nil, age: 30, heightCm: nil, units: .metric)
    }
}
