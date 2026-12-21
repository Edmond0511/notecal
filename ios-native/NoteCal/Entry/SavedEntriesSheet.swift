import NoteCalKit
import SwiftData
import SwiftUI

/// Adds saved foods to `date`.
struct SavedEntriesSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SavedEntryRecord.lastUsedAt, order: .reverse) private var records: [SavedEntryRecord]
    let date: DayKey

    @State private var searchText = ""
    @State private var selectedIDs: Set<String> = []
    @State private var isAdding = false
    @State private var showsPaywall = false
    @State private var errorMessage: String?

    var body: some View {
        // Values, because a record deleted by a sync must not be read again.
        let entries = records.map(\.value)
        let selected = entries.filter { selectedIDs.contains($0.id) }
        NavigationStack {
            list(entries)
                .navigationTitle("Saved Foods")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
                .safeAreaBar(edge: .bottom) { if !selected.isEmpty { selectionStrip(selected) } }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: selectedIDs)
        .fullScreenCover(isPresented: $showsPaywall) { PaywallView { showsPaywall = false } }
        .alert("Something went wrong", isPresented: Binding { errorMessage != nil } set: { if !$0 { errorMessage = nil } }) {} message: {
            Text(errorMessage ?? "")
        }
    }

    private func list(_ entries: [SavedEntry]) -> some View {
        let query = searchText.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = query.isEmpty ? entries : entries.filter { $0.rawText.lowercased().contains(query) }
        return List(matches, id: \.id) { row($0) }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView("No saved foods yet", systemImage: "bookmark",
                                           description: Text("Tap the Save button on any food entry to add it here for quick access"))
                } else if matches.isEmpty {
                    ContentUnavailableView("No results found", systemImage: "magnifyingglass", description: Text("Try a different search term"))
                }
            }
    }

    private func row(_ entry: SavedEntry) -> some View {
        let isSelected = selectedIDs.contains(entry.id)
        var macros = entry.items.map(\.macros).reduce(into: Macros(kcal: 0, protein: 0, fat: 0, carbs: 0)) { total, macros in
            total.protein += macros.protein
            total.fat += macros.fat
            total.carbs += macros.carbs
        }
        macros.kcal = entry.totalKcal
        return Button { selectedIDs.formSymmetricDifference([entry.id]) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.label).font(.headline).lineLimit(1)
                    SavedEntriesMacros(macros: macros)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { delete(entry.id) }
        }
    }

    /// Holds the Add button because iOS hides the navigation bar during a search.
    private func selectionStrip(_ selected: [SavedEntry]) -> some View {
        let calories = NumberFormat.jsString(NumberFormat.jsRound(selected.reduce(0) { $0 + $1.totalKcal }))
        return VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer {
                    HStack {
                        ForEach(selected, id: \.id) { entry in
                            Button { selectedIDs.remove(entry.id) } label: {
                                HStack(spacing: 4) {
                                    Text(entry.label).lineLimit(1).frame(maxWidth: 140)
                                    Image(systemName: "xmark").foregroundStyle(.secondary)
                                }
                                .fixedSize()
                            }
                            .accessibilityLabel("Remove \(entry.label)")
                        }
                    }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .tint(.primary)
            }
            .scrollClipDisabled()
            HStack {
                Text("\(selected.count) \(selected.count == 1 ? "item" : "items") · \(calories) cal")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add", systemImage: "checkmark", action: add).buttonStyle(.glassProminent).disabled(isAdding)
            }
        }
        .padding()
    }

    private func add() {
        // Home already gates this sheet, but Pro can expire while it is open.
        guard session.subscriptions?.isPro == true else { return showsPaywall = true }
        isAdding = true
        Task {
            do {
                try await LibraryStore(session: session)?.useSavedEntries(ids: selectedIDs, date: date)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isAdding = false
            }
        }
    }

    private func delete(_ id: String) {
        selectedIDs.remove(id)
        Task {
            do { try await LibraryStore(session: session)?.deleteSavedEntry(id: id) } catch { errorMessage = error.localizedDescription }
        }
    }
}
