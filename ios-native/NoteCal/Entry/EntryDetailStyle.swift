import NoteCalKit
import SwiftUI

extension View {
    func detailPill(_ fill: some ShapeStyle = .quaternary.opacity(0.5)) -> some View {
        font(.caption.weight(.medium)).monospacedDigit().lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(fill, in: .capsule)
    }

    /// The radius matches native `List` sections.
    func detailCard() -> some View {
        padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(.rect(cornerRadius: 26))
    }

    /// Grows the tap target without moving anything.
    func tapArea(top: CGFloat, leading: CGFloat = 0, bottom: CGFloat, trailing: CGFloat = 0) -> some View {
        padding(EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing))
            .contentShape(.rect)
            .padding(EdgeInsets(top: -top, leading: -leading, bottom: -bottom, trailing: -trailing))
    }

    /// Fades scrolled content into the page color under the title and at the bottom edge.
    func detailPage() -> some View {
        let page = Color(.systemGroupedBackground), clear = page.opacity(0)
        return contentMargins(.bottom, 48, for: .scrollContent)
            .scrollEdgeEffectHidden(true, for: .all)
            .overlay {
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: page, location: 0.5), .init(color: clear, location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 84)
                    Spacer(minLength: 0)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                Color.clear.frame(height: 48)
                    .background { LinearGradient(colors: [clear, page], startPoint: .top, endPoint: .bottom).ignoresSafeArea(edges: .bottom) }
                    .allowsHitTesting(false)
            }
            .background(page)
    }
}

extension Double {
    var wholeText: String { NumberFormat.jsRound(self).formatted(.number.locale(Locale(identifier: "en_US"))) }
}

struct EntryDetailTotal: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: Entry
    let nutrients: [ItemMath.Nutrient]
    @State private var isExpanded = false

    var body: some View {
        VStack(spacing: 16) {
            Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { isExpanded.toggle() } } label: {
                HStack(spacing: 8) {
                    NutrientIcon(.kcal)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { title; Spacer(minLength: 0); calories }
                        VStack(alignment: .leading, spacing: 2) { title; calories }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .font(.headline)
                .tapArea(top: 16, leading: 16, bottom: isExpanded ? 8 : 16, trailing: 16)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            if isExpanded {
                ForEach(nutrients, id: \.self) { nutrient in
                    HStack(spacing: 8) {
                        NutrientIcon(nutrient)
                        Text(nutrient.title)
                        Spacer(minLength: 0)
                        Text(ItemMath.total(nutrient, of: entry.items).wholeText + nutrient.unit).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .transition(.opacity)
                }
            }
        }
        .detailCard()
    }

    private var title: Text { Text("Total Calories") }
    private var calories: Text { Text("\((entry.inlineKcal ?? 0).wholeText) cal").monospacedDigit() }
}
