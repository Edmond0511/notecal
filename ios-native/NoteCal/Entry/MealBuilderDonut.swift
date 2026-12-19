import Charts
import NoteCalKit
import SwiftUI

struct MealBuilderDonut: View {
    let macros: Macros

    private var rows: [(name: String, grams: Double, kcal: Double, icon: String, color: Color)] {
        [("Protein", macros.protein, macros.protein * 4, "fish.fill", .onboardingProtein),
         ("Carbs", macros.carbs, macros.carbs * 4, "laurel.leading", .onboardingCarbs),
         ("Fat", macros.fat, macros.fat * 9, "drop.fill", .onboardingFat)]
    }

    private func rounded(_ value: Double) -> String { NumberFormat.jsString(NumberFormat.jsRound(value)) }

    var body: some View {
        let isEmpty = rows.allSatisfy { $0.kcal <= 0 }
        HStack(spacing: 24) {
            Chart {
                if isEmpty {
                    SectorMark(angle: .value("Calories", 1), innerRadius: .ratio(0.84)).foregroundStyle(Color(.systemGray5))
                } else {
                    ForEach(rows, id: \.name) { row in
                        SectorMark(angle: .value("Calories", row.kcal), innerRadius: .ratio(0.84), angularInset: 1).foregroundStyle(row.color)
                    }
                }
            }
            .frame(width: 96, height: 96)
            .overlay {
                VStack(spacing: 0) {
                    Text(rounded(macros.kcal)).font(.title3.bold()).minimumScaleFactor(0.6).lineLimit(1)
                    Text("cal").font(.caption).foregroundStyle(.secondary)
                }
                .padding(14)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(rounded(macros.kcal)) calories")
            VStack(spacing: 8) {
                ForEach(rows, id: \.name) { row in
                    HStack {
                        Image(systemName: row.icon).foregroundStyle(row.color).frame(width: 20).accessibilityHidden(true)
                        Text(row.name).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(rounded(row.grams))g").fontWeight(.semibold)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.subheadline)
        }
        .padding(.vertical, 4)
    }
}
