import NoteCalKit
import os
import SwiftData
import SwiftUI

extension EnvironmentValues {
    /// Set when the meal builder opens `SearchSheet` or `BarcodeSheet`. Those then call it with the food the user picked
    /// and dismiss themselves, instead of adding the food to the day.
    @Entry var addMealIngredient: (@MainActor (CustomMealItem) -> Void)?
}

/// Creates a meal, starting with `items`, or edits `meal`.
struct MealBuilderSheet: View {
    private static let logger = Logger(subsystem: "NoteCal", category: "meals")

    @Environment(AppSession.self) private var session
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    private let date: DayKey
    private let meal: CustomMeal?

    @State private var name: String
    @State private var items: [CustomMealItem]
    @State private var sheet: Sheet?
    @State private var confirmsDelete = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var deleted = false

    private enum Sheet: Identifiable {
        case search, barcode, facts, ingredient(CustomMealItem)

        var id: String {
            switch self {
            case .search: "search"
            case .barcode: "barcode"
            case .facts: "facts"
            case .ingredient(let item): item.id
            }
        }

        var isCamera: Bool { if case .barcode = self { true } else { false } }
    }

    init(date: DayKey, meal: CustomMeal? = nil, items: [CustomMealItem] = []) {
        (self.date, self.meal) = (date, meal)
        _name = State(initialValue: meal?.name ?? "")
        _items = State(initialValue: meal?.items ?? items)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("New Meal", text: $name).font(.title3.weight(.semibold)).textInputAutocapitalization(.words).submitLabel(.done)
                Section {
                    MealBuilderDonut(macros: LibraryStore.totalMacros(of: items))
                } header: {
                    HStack {
                        Text("Nutrition")
                        Spacer()
                        Button("See All") { sheet = .facts }.font(.subheadline).textCase(nil)
                    }
                }
                Section("Ingredients") {
                    ForEach(items, id: \.id) { item in
                        Button { sheet = .ingredient(item) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.label).font(.headline).lineLimit(1)
                                SavedEntriesMacros(macros: item.macros)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { items.remove(atOffsets: $0) }
                    Menu {
                        Button("Scan barcode", systemImage: "barcode.viewfinder") { sheet = .barcode }
                        Button("Search food", systemImage: "magnifyingglass") { sheet = .search }
                    } label: {
                        Label("Add Ingredients", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }
                }
                if meal != nil {
                    Button("Delete Meal", systemImage: "trash", role: .destructive) { confirmsDelete = true }.foregroundStyle(.red)
                }
            }
            .navigationTitle(meal == nil ? "New Meal" : "Edit Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", action: save).disabled(trimmedName.isEmpty || items.isEmpty || isSaving)
                }
            }
        }
        .sheet(item: sheet(isCamera: false)) { content($0).modelContext(modelContext) }
        .fullScreenCover(item: sheet(isCamera: true)) { content($0).modelContext(modelContext) }
        .alert("Delete Meal", isPresented: $confirmsDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive, action: delete)
        } message: { Text("Delete \"\(meal?.name ?? "")\"? This can't be undone.") }
        .alert("Something went wrong", isPresented: Binding { errorMessage != nil } set: { if !$0 { errorMessage = nil } }) {} message: {
            Text(errorMessage ?? "")
        }
        .sensoryFeedback(.warning, trigger: deleted)
    }

    private func sheet(isCamera: Bool) -> Binding<Sheet?> {
        Binding { sheet?.isCamera == isCamera ? sheet : nil } set: { new in
            if new != nil || sheet?.isCamera == isCamera { sheet = new }
        }
    }

    @ViewBuilder private func content(_ sheet: Sheet) -> some View {
        switch sheet {
        case .search: SearchSheet(date: date).environment(\.addMealIngredient) { items.append($0) }
        case .barcode: BarcodeSheet(date: date).environment(\.addMealIngredient) { items.append($0) }
        case .facts: NutritionFactsView(items: items)
        case .ingredient(let item):
            MealBuilderIngredient(item: item) { changed in
                guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
                if let changed { items[index] = changed } else { items.remove(at: index) }
            }
        }
    }

    private func save() {
        isSaving = true
        Task {
            do {
                let store = LibraryStore(session: session)
                if let meal {
                    try await store?.updateMeal(id: meal.id, name: trimmedName, items: items)
                } else {
                    try await store?.addMeal(name: trimmedName, items: items)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }

    /// Closes at once: the store waits for the server after the local delete.
    private func delete() {
        guard let meal else { return }
        deleted = true
        Task {
            do { try await LibraryStore(session: session)?.deleteMeal(id: meal.id) } catch {
                Self.logger.error("Could not delete a meal: \(error.localizedDescription)")
            }
        }
        dismiss()
    }
}
