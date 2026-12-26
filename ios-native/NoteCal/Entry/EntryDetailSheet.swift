import NoteCalKit
import SwiftData
import SwiftUI

struct EntryDetailSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    private let entryID: String
    @Query private var records: [FoodEntryRecord]

    init(entryID: String) {
        self.entryID = entryID
        _records = Query(filter: #Predicate { $0.id == entryID })
    }

    var body: some View {
        // A value, because a record deleted by a sync must not be read again.
        if let entry = records.first?.value {
            EntryDetails(entry: entry) { dismiss() } onEdit: { edit, itemID in
                try await ItemStore(session: session)?.apply(edit, entryID: entryID, itemID: itemID)
            } onCorrect: { item, feedback in
                try await ItemStore(session: session)?.correctItem(entryID: entryID, itemID: item.id, feedback: feedback)
            }
        } else {
            Color.clear.onAppear { dismiss() }
        }
    }
}

/// The foods of an entry, which may not be saved yet.
struct EntryDetails: View {
    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: Entry
    let onClose: () -> Void
    let onEdit: (ItemMath.Edit, _ itemID: String) async throws -> Void
    let onCorrect: (FoodItem, _ feedback: String) async throws -> Void
    @Query private var goals: [GoalsRecord]
    @Query private var savedEntries: [SavedEntryRecord]
    @State private var savedID: String?
    @State private var editor: EntryDetailEditor?
    @State private var showsPaywall = false
    @State private var errorMessage: String?
    @State private var saveToggles = 0
    @State private var hasOpened = false
    @State private var asksFood = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Nutrition Details")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", action: onClose) }
                    if entry.status == .ok, !entry.items.isEmpty {
                        ToolbarItem(placement: .primaryAction) {
                            Button(savedID == nil ? "Save entry" : "Remove from saved", systemImage: savedID == nil ? "bookmark" : "bookmark.fill",
                                   action: toggleSaved)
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

    private var content: some View {
        let micros = micros, foods = entry.items.filter { !ItemMath.isWater($0) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                ForEach(foods, id: \.id) { item in
                    EntryDetailItem(item: item, micros: micros, showsValues: hasOpened || reduceMotion) { edit($0) } onRevert: {
                        change(item, .revertAll)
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

    private var header: some View {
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
                change(item, .nutrient(nutrient, value))
            } onRevert: {
                change(item, .revert(nutrient))
            }
        case .quantity(let item):
            EntryDetailQuantityEditor(item: item) { quantity in
                change(item, .quantity(quantity))
            }
        case .confidence(let item): EntryDetailConfidence(item: item)
        case .correction(let item):
            EntryDetailCorrection { try await onCorrect(item, $0) }
        }
    }

    private func edit(_ editor: EntryDetailEditor) {
        if case .correction = editor, session.subscriptions?.isPro != true { return showsPaywall = true }
        self.editor = editor
    }

    private func findSaved() {
        do { savedID = try LibraryStore(session: session)?.savedEntry(matching: entry.rawText)?.id } catch { errorMessage = error.localizedDescription }
    }

    private func toggleSaved() {
        guard let store = LibraryStore(session: session) else { return }
        saveToggles += 1
        Task {
            do {
                if let savedID { try await store.deleteSavedEntry(id: savedID) } else { try await store.saveEntry(entry) }
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func change(_ item: FoodItem, _ edit: ItemMath.Edit) {
        Task { do { try await onEdit(edit, item.id) } catch { errorMessage = error.localizedDescription } }
    }
}
