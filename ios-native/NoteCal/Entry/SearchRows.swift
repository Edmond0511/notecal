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
                    Text(pick.name).font(.headline).lineLimit(1)
                    if let brand = pick.brand { Text(brand).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    SavedEntriesMacros(macros: pick.macros)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            Button(action: onToggle) { PickMark(isPicked: isSelected) }
                .accessibilityLabel(isSelected ? "Remove \(pick.name)" : "Add \(pick.name)")
                .sensoryFeedback(.impact(weight: .light), trigger: isSelected)
        }
        .buttonStyle(.plain)
    }
}
