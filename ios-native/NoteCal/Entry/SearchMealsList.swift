import NoteCalKit
import SwiftData
import SwiftUI

/// The rows of the My Meals tab.
struct SearchMealsList: View {
    @Query(sort: \CustomMealRecord.lastUsedAt, order: .reverse) private var meals: [CustomMealRecord]
    let query: String
    let onOpen: (CustomMeal) -> Void
    let onLog: (String) -> Void
    let onDelete: (String) -> Void

    var body: some View {
        let matches = meals.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        if meals.isEmpty {
            ContentUnavailableView("No custom meals yet", systemImage: "fork.knife",
                                   description: Text("Save foods you often eat together and add them in one tap"))
                .listRowBackground(Color.clear)
        } else if matches.isEmpty {
            Text("No meals match \"\(query)\"").foregroundStyle(.secondary).listRowBackground(Color.clear)
        }
        ForEach(matches) { meal in
            HStack {
                Button { onOpen(meal.value) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(meal.name) · \(meal.items.count) \(meal.items.count == 1 ? "item" : "items")").lineLimit(1)
                        SavedEntriesMacros(macros: meal.totalMacros)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                Button("Add \(meal.name)", systemImage: "plus.circle") { onLog(meal.id) }
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .swipeActions {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    onDelete(meal.id)
                }
            }
        }
    }
}
