import NoteCalKit
import SwiftUI

struct BmiNumberLine: View {
    let bmi: Double
    @State private var showsInfo = false

    var body: some View {
        let category = GoalsCalculator.getBMICategory(bmi), color = Color(hex: category.color)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(NumberFormat.toFixed(bmi, 1)).font(.title.bold()).monospacedDigit().contentTransition(.numericText(value: bmi))
                Text(category.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(color.opacity(0.1), in: .capsule)
                Spacer()
                Button("About BMI", systemImage: "info.circle") { showsInfo = true }.labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            bar(color)
            HStack(spacing: 2) {
                ForEach(BmiScale.zones, id: \.label) { Text($0.label).frame(maxWidth: .infinity) }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        .animation(.snappy, value: bmi)
        .padding(.vertical, 4)
        .sheet(isPresented: $showsInfo) { BmiInfoView().presentationDetents([.medium, .large]) }
    }

    private func bar(_ color: Color) -> some View {
        HStack(spacing: 2) {
            ForEach(BmiScale.zones, id: \.label) { Color(hex: GoalsCalculator.getBMICategory($0.range.lowerBound).color) }
        }
        .frame(height: 8)
        .clipShape(.capsule)
        .overlay {
            GeometryReader { proxy in
                Circle()
                    .fill(.white)
                    .strokeBorder(color, lineWidth: 4)
                    .frame(width: 18, height: 18)
                    .position(x: BmiScale.position(bmi) * proxy.size.width, y: proxy.size.height / 2)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct BmiInfoView: View {
    @Environment(\.dismiss) private var dismiss

    private static let ranges = [(17.0, "Below 18.5"), (20, "18.5 – 24.9"), (27, "25 – 29.9"), (35, "30 and above")]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Body Mass Index (BMI) is a measure of body composition calculated from your height and weight. It provides a general indication of whether your weight falls within a healthy range.")
                }
                Section {
                    ForEach(Self.ranges, id: \.0) { bmi, range in
                        let category = GoalsCalculator.getBMICategory(bmi)
                        LabeledContent { Text(range) } label: {
                            Label { Text(category.label) } icon: { Image(systemName: "circle.fill").font(.caption2).foregroundStyle(Color(hex: category.color)) }
                        }
                    }
                } footer: {
                    Text("BMI does not distinguish between muscle and fat mass and may not be accurate for athletes, elderly individuals, or during pregnancy.")
                }
            }
            .navigationTitle("About BMI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close", systemImage: "xmark") { dismiss() } }
        }
    }
}

private extension Color {
    /// "#RRGGBB", as `GoalsCalculator` returns it.
    init(hex: String) {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

#Preview {
    List { ForEach([16, 22, 27.4, 41], id: \.self) { BmiNumberLine(bmi: $0) } }
}
