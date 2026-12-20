import NoteCalKit
import SwiftData
import SwiftUI

struct EntryDetailSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    private let entryID: String
    @Query private var records: [FoodEntryRecord]
    @Query private var goals: [GoalsRecord]
    @Query private var savedEntries: [SavedEntryRecord]
    @State private var savedID: String?
    @State private var editor: EntryDetailEditor?
    @State private var showsPaywall = false
    @State private var errorMessage: String?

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
    }

    private func content(_ entry: Entry) -> some View {
        let micros = micros
        return List {
            Section { header(entry) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            ForEach(entry.items.filter { !ItemMath.isWater($0) }, id: \.id) { item in
                EntryDetailItem(item: item, micros: micros) { edit($0) } onRevert: {
                    update { try await $0.revertAll(entryID: entryID, itemID: item.id) }
                }
            }
            Section {
                DisclosureGroup {
                    ForEach([.protein, .fat, .carbs] + micros, id: \.self) { nutrient in
                        LabeledContent { Text("\(whole(ItemMath.total(nutrient, of: entry.items)))\(nutrient.unit)") } label: {
                            Label { Text(nutrient.title) } icon: { Image(systemName: nutrient.symbol).foregroundStyle(nutrient.color) }
                        }
                    }
                } label: {
                    LabeledContent { Text("\(whole(entry.inlineKcal ?? 0)) cal").foregroundStyle(.primary) } label: {
                        Label { Text("Total Calories") } icon: {
                            Image(systemName: ItemMath.Nutrient.kcal.symbol).foregroundStyle(ItemMath.Nutrient.kcal.color)
                        }
                    }
                    .font(.headline)
                }
            }
        }
    }

    private func header(_ entry: Entry) -> some View {
        let isDay = (6..<18).contains(Calendar.current.component(.hour, from: entry.createdAt))
        let color: Color = isDay ? .orange : .indigo
        return VStack(alignment: .leading, spacing: 8) {
            Text(EntryParsing.foodText(fromLine: entry.rawText, mode: .dash) ?? entry.rawText).font(.title2.weight(.semibold))
            HStack(spacing: 4) {
                Image(systemName: isDay ? "sun.max.fill" : "moon.fill").accessibilityHidden(true)
                Text(entry.createdAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"))))
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.14), in: .capsule)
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
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task {
            do {
                if let savedID { try await store.deleteSavedEntry(id: savedID) } else { try await store.saveEntry(entry) }
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func whole(_ value: Double) -> String { NumberFormat.jsString(NumberFormat.jsRound(value)) }

    private func update(_ change: @escaping (ItemStore) async throws -> Void) {
        guard let store = ItemStore(session: session) else { return }
        Task { do { try await change(store) } catch { errorMessage = error.localizedDescription } }
    }
}
