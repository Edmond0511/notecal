import NoteCalKit
import SwiftUI

struct EntryDetailReasoning: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let reasoning: NutritionReasoning
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !reasoning.interpretation.isEmpty { block("Summary") { Text(summary) } }
            if let text = reasoning.dataSource, !text.isEmpty, text != "No source available" {
                block("Source") { sources(SourceText.parts(of: text)) }
            }
            if !reasoning.assumptions.isEmpty {
                Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { isExpanded.toggle() } } label: {
                    HStack(spacing: 4) {
                        Text(isExpanded ? "Fewer Details" : "More Details")
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).accessibilityHidden(true)
                    }
                    .foregroundStyle(.secondary)
                    .tapArea(top: 12, bottom: 16)
                }
                if isExpanded {
                    block("Assumptions") { Text(assumptions) }.transition(.opacity)
                }
            }
        }
        .font(.subheadline)
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summary: String {
        guard let notes = reasoning.portionNotes, !notes.isEmpty, notes != "N/A" else { return reasoning.interpretation }
        return "\(reasoning.interpretation) \(notes)"
    }

    private var assumptions: String {
        let items = reasoning.assumptions
        return items.count > 1 ? items.map { "• \($0)" }.joined(separator: "\n") : items.joined()
    }

    private func block(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.semibold).foregroundStyle(.secondary)
            content()
        }
    }

    @ViewBuilder private func sources(_ parts: [SourceText.Part]) -> some View {
        let plain = parts.filter { $0.url == nil }.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let urls = parts.compactMap(\.url)
        let isAIEstimate = SourceText.isAIEstimate(plain)
        if !isAIEstimate, plain.contains(where: \.isLetter) { Text(plain) }
        if isAIEstimate || !urls.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if isAIEstimate {
                        HStack(spacing: 4) {
                            AIIcon()
                            Text("AI estimate")
                        }
                        .detailPill()
                        .padding(.top, 24)
                    }
                    ForEach(Array(urls.enumerated()), id: \.offset) { _, url in
                        Link(destination: url) {
                            HStack(spacing: 4) {
                                favicon(for: url)
                                Text(SourceText.label(for: url))
                            }
                            .detailPill()
                            .padding(.top, 24)
                            .contentShape(.rect)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.leading, 16, for: .scrollContent)
            .contentMargins(.trailing, 56, for: .scrollContent)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 16)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 56)
                }
            }
            .padding(.horizontal, -16)
            .padding(.top, -20)
        }
    }

    private func favicon(for url: URL) -> some View {
        let query = [URLQueryItem(name: "domain", value: url.host()), URLQueryItem(name: "sz", value: "64")]
        return AsyncImage(url: URL(string: "https://www.google.com/s2/favicons")?.appending(queryItems: query)) { phase in
            if let image = phase.image { image.resizable().scaledToFit().clipShape(.rect(cornerRadius: 3)) } else { Image(systemName: "link") }
        }
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}

private struct AIIcon: View {
    var body: some View {
        Image("ai-stars")
            .resizable()
            .scaledToFit()
            .frame(width: 14, height: 14)
            .foregroundStyle(LinearGradient(colors: [Color(hex: 0x93A5FB), Color(hex: 0x4A66EC)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .accessibilityHidden(true)
    }
}

struct EntryDetailConfidence: View {
    let item: FoodItem

    static func colors(_ confidence: Double) -> (tint: Color, text: Color) {
        let (tint, text) = confidence >= 0.8 ? (Color(hex: 0x93BD5A), Color(hex: 0x4A7328))
            : confidence >= 0.5 ? (Color(hex: 0xF2CB4B), Color(hex: 0x80620C)) : (Color(hex: 0xF7A35C), Color(hex: 0x9C4F14))
        return (tint, Color(light: text, dark: tint))
    }

    private var level: String { item.confidence >= 0.8 ? "High" : item.confidence >= 0.5 ? "Medium" : "Low" }

    var body: some View {
        let text = ConfidenceText(item)
        EntryDetailPopup("\(level) Confidence", initialHeight: 200) {
            VStack(alignment: .leading, spacing: 12) {
                Text(ConfidenceText.percent(item.confidence)).font(.largeTitle.bold()).foregroundStyle(Self.colors(item.confidence).text)
                Text(linked(text.facts))
                if !text.score.isEmpty { Text(linked(text.score)).foregroundStyle(.secondary) }
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
    }

    private func linked(_ text: String) -> AttributedString {
        SourceText.parts(of: text).reduce(into: AttributedString()) { result, part in
            var text = AttributedString(part.text)
            text.link = part.url
            result += text
        }
    }
}

#Preview {
    List {
        EntryDetailReasoning(
            reasoning: NutritionReasoning(interpretation: "One medium apple.", assumptions: ["Raw", "With skin"],
                                          dataSource: "[USDA](https://fdc.nal.usda.gov/food/1)", confidenceExplanation: "Common food."))
    }
}
