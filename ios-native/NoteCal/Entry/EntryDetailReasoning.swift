import NoteCalKit
import SwiftUI

struct EntryDetailReasoning: View {
    let reasoning: NutritionReasoning
    let source: FoodSource

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !reasoning.interpretation.isEmpty { block("Summary") { Text(summary) } }
            if !reasoning.assumptions.isEmpty {
                block("Assumptions") {
                    ForEach(Array(reasoning.assumptions.enumerated()), id: \.offset) { Text(reasoning.assumptions.count > 1 ? "• \($1)" : $1) }
                }
            }
            if let explanation = reasoning.confidenceExplanation, !explanation.isEmpty { block("Confidence") { Text(explanation) } }
            if let text = reasoning.dataSource, !text.isEmpty, text != "No source available" {
                // The fatsecret pill is its own required attribution.
                block(source == .fs ? nil : "Source") { sources(SourceText.parts(of: text)) }
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summary: String {
        guard let notes = reasoning.portionNotes, !notes.isEmpty, notes != "N/A" else { return reasoning.interpretation }
        return "\(reasoning.interpretation) \(notes)"
    }

    private func block(_ title: String?, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title { Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            content()
        }
    }

    @ViewBuilder private func sources(_ parts: [SourceText.Part]) -> some View {
        let plain = parts.filter { !$0.isLink }.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        if !plain.isEmpty { Text(plain) }
        ForEach(Array(parts.filter(\.isLink).enumerated()), id: \.offset) { _, part in
            if let url = part.url {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        favicon(for: url)
                        Text(SourceText.label(for: url))
                    }
                }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            } else {
                Text(part.text)
            }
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

    static func color(_ confidence: Double) -> Color { confidence >= 0.8 ? .primary : confidence >= 0.5 ? .orange : .red }
    static func text(_ confidence: Double) -> String { "\(NumberFormat.jsString(NumberFormat.jsRound(confidence * 100)))%" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(Self.text(item.confidence)).font(.title.bold()).foregroundStyle(Self.color(item.confidence))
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
