import NoteCalKit
import SwiftUI

extension CalendarDots.Dot {
    var color: Color {
        switch self {
        case .green: Color(red: 76 / 255, green: 175 / 255, blue: 80 / 255)
        case .yellow: Color(red: 1, green: 193 / 255, blue: 7 / 255)
        case .red: Color(red: 239 / 255, green: 83 / 255, blue: 80 / 255)
        }
    }
}

/// Push it inside a `NavigationStack`.
struct CalendarLegendView: View {
    var body: some View {
        List {
            Section {
                row(.green, "On target", "90% or more of daily calorie goal")
                row(.yellow, "Partial", "within 50–89% of daily calorie goal")
                row(.red, "Under target", "Less than 50% of daily calorie goal")
                row(nil, "No data", "No food logged or no goal set")
            } header: {
                Text("Dot Indicators")
            } footer: {
                Text("Colored dots appear below each date on the calendar to show how your daily intake compares to your calorie goal.")
            }
        }
        .navigationTitle("Calendar Legend")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ dot: CalendarDots.Dot?, _ title: String, _ subtitle: String) -> some View {
        HStack(spacing: 14) {
            Circle()
                .fill(dot?.color ?? .clear)
                .strokeBorder(dot == nil ? Color(.systemGray4) : .clear, lineWidth: 1.5)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview { NavigationStack { CalendarLegendView() } }
