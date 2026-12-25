import NoteCalKit
import SwiftData
import SwiftUI

struct EntryDetailSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let entryID: String
    @Query private var records: [FoodEntryRecord]
    @Query private var goals: [GoalsRecord]
    @Query private var savedEntries: [SavedEntryRecord]
    @State private var savedID: String?
    @State private var editor: EntryDetailEditor?
    @State private var showsPaywall = false
    @State private var errorMessage: String?
    @State private var saveToggles = 0
    @State private var hasOpened = false
    @State private var asksFood = false

    init(entryID: String) {
        self.entryID = entryID
        _records = Query(filter: #Predicate { $0.id == entryID })
    }

    var body: some View {
        NavigationStack {
            Group {
                // A value, because a record deleted by a sync must not be read again.
                if let entry = records.first?.value { content(entry) } else { Color.clear.onAppear { dismiss() } }
            }
            .navigationTitle("Nutrition Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                if let entry = records.first?.value, entry.status == .ok, !entry.items.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button(savedID == nil ? "Save entry" : "Remove from saved", systemImage: savedID == nil ? "bookmark" : "bookmark.fill") {
                            toggleSaved(entry)
                        }
                    }
                }
            }
        }
        .onChange(of: savedEntries.map(\.id), initial: true) { findSaved() }
        .sheet(item: $editor, content: editorSheet)
        .fullScreenCover(isPresented: $showsPaywall) { PaywallView { showsPaywall = false } }
        .weightErrorAlert($errorMessage)
        .sensoryFeedback(.impact(weight: .medium), trigger: saveToggles)
    }

    private func content(_ entry: Entry) -> some View {
        let micros = micros, foods = entry.items.filter { !ItemMath.isWater($0) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header(entry)
                ForEach(foods, id: \.id) { item in
                    EntryDetailItem(item: item, micros: micros, showsValues: hasOpened || reduceMotion) { edit($0) } onRevert: {
                        update { try await $0.revertAll(entryID: entryID, itemID: item.id) }
                    }
                }
                EntryDetailTotal(entry: entry, nutrients: [.protein, .fat, .carbs] + micros, showsValues: hasOpened || reduceMotion)
                if !foods.isEmpty { somethingOff(foods) }
            }
            .padding()
        }
        .detailPage()
        .task {
            // Any sooner and the numbers roll while the sheet is still sliding up.
            try? await Task.sleep(for: .seconds(0.4))
            hasOpened = true
        }
    }

    private func somethingOff(_ foods: [FoodItem]) -> some View {
        Button { if foods.count > 1 { asksFood = true } else { edit(.correction(foods[0])) } } label: {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
                Text("Something Off?")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .confirmationDialog("Which food is off?", isPresented: $asksFood, titleVisibility: .visible) {
            ForEach(foods, id: \.id) { food in Button(food.label) { edit(.correction(food)) } }
        }
        .frame(maxWidth: .infinity)
    }

    private func header(_ entry: Entry) -> some View {
        let isDay = (6..<18).contains(Calendar.current.component(.hour, from: entry.createdAt))
        return VStack(alignment: .leading, spacing: 4) {
            Text(EntryParsing.withoutDash(entry.rawText)).font(.title2.weight(.semibold))
            HStack(spacing: 4) {
                Image(systemName: isDay ? "sun.max" : "moon").accessibilityHidden(true)
                Text(entry.createdAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"))))
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    /// The optional nutrients the user tracks.
    private var micros: [ItemMath.Nutrient] {
        guard let targets = goals.first?.manualTargets else { return [] }
        return [(.fiber, targets.fiber), (.sugar, targets.sugar), (.sodium, targets.sodium), (.potassium, targets.potassium)]
            .compactMap { $1 == nil ? nil : $0 }
    }

    @ViewBuilder private func editorSheet(_ editor: EntryDetailEditor) -> some View {
        switch editor {
        case .nutrient(let nutrient, let item):
            EntryDetailNutrientEditor(nutrient: nutrient, current: nutrient.value(in: item.macros) ?? 0,
                                      original: item.originalMacros.flatMap(nutrient.value)) { value in
                update { try await $0.setNutrient(nutrient, to: value, entryID: entryID, itemID: item.id) }
            } onRevert: {
                update { try await $0.revertNutrient(nutrient, entryID: entryID, itemID: item.id) }
            }
        case .quantity(let item):
            EntryDetailQuantityEditor(item: item) { quantity in
                update { try await $0.setQuantity(quantity, entryID: entryID, itemID: item.id) }
            }
        case .confidence(let item): EntryDetailConfidence(item: item)
        case .correction(let item):
            EntryDetailCorrection { feedback in
                try await ItemStore(session: session)?.correctItem(entryID: entryID, itemID: item.id, feedback: feedback)
            }
        }
    }

    private func edit(_ editor: EntryDetailEditor) {
        if case .correction = editor, session.subscriptions?.isPro != true { return showsPaywall = true }
        self.editor = editor
    }

    private func findSaved() {
        guard let text = records.first?.rawText else { return }
        do { savedID = try LibraryStore(session: session)?.savedEntry(matching: text)?.id } catch { errorMessage = error.localizedDescription }
    }

    private func toggleSaved(_ entry: Entry) {
        guard let store = LibraryStore(session: session) else { return }
        saveToggles += 1
        Task {
            do {
                if let savedID { try await store.deleteSavedEntry(id: savedID) } else { try await store.saveEntry(entry) }
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func update(_ change: @escaping (ItemStore) async throws -> Void) {
        guard let store = ItemStore(session: session) else { return }
        Task { do { try await change(store) } catch { errorMessage = error.localizedDescription } }
    }
}
