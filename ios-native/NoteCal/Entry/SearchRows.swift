import NoteCalKit
import SwiftUI

struct SearchResultRow: View {
    let pick: SearchPick
    let isSelected: Bool
    let onOpen: () -> Void
    let onToggle: () -> Void

    var body: some View {
        HStack {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(pick.name).lineLimit(1)
                    if let brand = pick.brand { Text(brand).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    SavedEntriesMacros(macros: pick.macros)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            Button(isSelected ? "Remove \(pick.name)" : "Add \(pick.name)", systemImage: isSelected ? "checkmark.circle.fill" : "plus.circle", action: onToggle)
                .labelStyle(.iconOnly)
                .font(.title2)
                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .sensoryFeedback(.impact(weight: .light), trigger: isSelected)
        }
        .buttonStyle(.plain)
    }
}

struct SearchSelectionStrip: View {
    @Binding var picks: [SearchPick]
    let onOpen: (SearchPick) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(picks) { pick in
                        HStack(spacing: 8) {
                            Button(pick.name) { onOpen(pick) }.lineLimit(1).frame(maxWidth: 160)
                            Button("Remove \(pick.name)", systemImage: "xmark") { picks.removeAll { $0.id == pick.id } }
                                .labelStyle(.iconOnly)
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemBackground), in: .capsule)
                    }
                }
            }
            Text("\(picks.count) \(picks.count == 1 ? "item" : "items") · \(NumberFormat.jsString(picks.reduce(0) { $0 + $1.macros.kcal })) cal")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
    }
}
