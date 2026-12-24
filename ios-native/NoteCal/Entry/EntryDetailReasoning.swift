import NoteCalKit
import SwiftUI

struct EntryDetailReasoning: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let reasoning: NutritionReasoning
    let source: FoodSource
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !reasoning.interpretation.isEmpty { block("Summary") { Text(summary) } }
            if let text = reasoning.dataSource, !text.isEmpty, text != "No source available" {
                // The fatsecret pill is its own required attribution.
                block(source == .fs ? nil : "Source") { sources(SourceText.parts(of: text)) }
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

    private func block(_ title: String?, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title { Text(title).foregroundStyle(.secondary) }
            content()
        }
    }

    @ViewBuilder private func sources(_ parts: [SourceText.Part]) -> some View {
        let plain = parts.filter { $0.url == nil }.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let urls = parts.compactMap(\.url)
        if plain.contains(where: \.isLetter) { Text(plain) }
        if !urls.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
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

struct EntryDetailConfidence: View {
    @Environment(\.dismiss) private var dismiss
    let item: FoodItem

    static func colors(_ confidence: Double) -> (tint: Color, text: Color) {
        if confidence >= 0.8 { return (Color(hex: 0x93BD5A), Color(hex: 0x4A7328)) }
        if confidence >= 0.5 { return (Color(hex: 0xF2CB4B), Color(hex: 0x80620C)) }
        return (Color(hex: 0xF7A35C), Color(hex: 0x9C4F14))
    }

    static func text(_ confidence: Double) -> String { "\(NumberFormat.jsString(NumberFormat.jsRound(confidence * 100)))%" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(Self.text(item.confidence)).font(.title.bold()).foregroundStyle(Self.colors(item.confidence).text)
                    Text(explanation)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("\(item.confidence >= 0.8 ? "High" : item.confidence >= 0.5 ? "Medium" : "Low") Confidence")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }

    private var explanation: AttributedString {
        let texts = [item.reasoning?.confidenceAnalysis, item.reasoning?.confidenceExplanation].compactMap(\.self)
        return SourceText.parts(of: texts.first { !$0.isEmpty } ?? fallback).reduce(into: AttributedString()) { result, part in
            var text = AttributedString(part.text)
            text.link = part.url
            result += text
        }
    }

    private var fallback: String {
        if item.confidence >= 0.8 { return "This food item was matched with high certainty using reliable nutrition databases." }
        if item.confidence >= 0.5 {
            return "This estimate is based on similar foods or general nutritional data. The portion size or specific variety may affect accuracy."
        }
        return "Limited data available for this item. The nutrition values are rough estimates based on similar foods."
    }
}

#Preview {
    List {
        EntryDetailReasoning(
            reasoning: NutritionReasoning(interpretation: "One medium apple.", assumptions: ["Raw", "With skin"],
                                          dataSource: "[USDA](https://fdc.nal.usda.gov/food/1)", confidenceExplanation: "Common food."),
            source: .ai)
    }
}
