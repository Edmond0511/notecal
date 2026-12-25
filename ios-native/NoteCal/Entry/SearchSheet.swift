import NoteCalKit
import os
import SwiftData
import SwiftUI

struct SearchSheet: View {
    private enum Phase: Equatable { case idle, searching, results(FoodSearchResponse), failed(String) }
    private enum Tab: String, CaseIterable { case search = "Search", meals = "My Meals" }
    private enum Kind: String, CaseIterable { case all = "All", common = "Common", branded = "Branded" }
    private struct MealDraft: Identifiable {
        let id = UUID()
        var meal: CustomMeal?
        var items: [CustomMealItem] = []
    }
    private static let logger = Logger(subsystem: "NoteCal", category: "search")

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.addMealIngredient) private var addMealIngredient
    let date: DayKey
    @State private var tab = Tab.search
    @State private var mealDraft: MealDraft?
    @State private var query = ""
    @State private var mealsQuery = ""
    @State private var isSearching = true
    @State private var phase = Phase.idle
    @State private var kind = Kind.all
    @State private var recents: [DatabaseSearchResult] = []
    @State private var picks: [SearchPick] = []
    @State private var detail: SearchPick?
    @State private var mealDeletes = 0
    @State private var isBusy = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if tab == .meals {
                    SearchMealsList(query: mealsQuery.trimmingCharacters(in: .whitespacesAndNewlines)) { mealDraft = MealDraft(meal: $0) } onLog: { id in
                        run { try await LibraryStore(session: session)?.useMeal(id: id, date: date) }
                    } onDelete: { deleteMeal(id: $0) }
                } else {
                    results
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .scrollDismissesKeyboard(.immediately)
            .overlay { if tab == .search { message } }
            .disabled(isBusy)
            .searchable(text: tab == .search ? $query : $mealsQuery, isPresented: $isSearching, placement: .toolbar, prompt: tab == .search ? "Search foods" : "Search my meals")
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .navigationTitle("Search Foods")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                if addMealIngredient == nil { ToolbarItem(placement: .principal) { tabPicker } }
                if tab == .meals {
                    ToolbarItem(placement: .primaryAction) { Button("New Meal", systemImage: "plus") { mealDraft = MealDraft() } }
                }
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
            .sensoryFeedback(.selection, trigger: tab)
            .sensoryFeedback(.warning, trigger: mealDeletes)
            .pickTray(isShown: tab == .search && !picks.isEmpty) {
                PickTray(items: picks.map { .init(id: $0.id, name: $0.name, kcal: $0.macros.kcal) }) { id in
                    detail = picks.first { $0.id == id }
                } onRemove: { id in
                    picks.removeAll { $0.id == id }
                } onAdd: { log(picks) }
                    .disabled(isBusy)
            }
            .navigationDestination(item: $detail) { pick in
                SearchDetailView(pick: pick, buttonTitle: buttonTitle(for: pick), onAddToMeal: addToMeal, onAdd: finish)
                    .navigationTitle("Search Foods")
                    .navigationBarTitleDisplayMode(.inline)
                    .disabled(isBusy)
            }
        }
        .task(id: SearchKey(tab: tab, query: trimmedQuery)) { await search() }
        .sheet(item: $mealDraft) { MealBuilderSheet(date: date, meal: $0.meal, items: $0.items).modelContext(modelContext) }
        .onAppear(perform: loadRecents)
        .searchErrorAlert($errorMessage)
    }

    private struct SearchKey: Equatable { let tab: Tab, query: String }

    private var tabPicker: some View {
        Picker("Show", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } }
            .pickerStyle(.segmented)
            .frame(width: 210)
    }

    private var addToMeal: ((SearchPick) -> Void)? {
        guard addMealIngredient == nil else { return nil }
        return { mealDraft = MealDraft(items: [$0.mealItem]) }
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var results: some View {
        switch phase {
        case .idle where !recents.isEmpty:
            Section {
                rows(recents)
            } header: {
                HStack {
                    Text("Recently Logged")
                    Spacer()
                    Button("Clear", action: clearRecents).font(.subheadline)
                }
            }
        case .results(let response):
            if !response.isEmpty {
                // With only one kind of food there is nothing to filter.
                let isMixed = !response.common.isEmpty && !response.branded.isEmpty
                Section {
                    rows(isMixed ? foods(in: response) : response.all)
                } header: {
                    if isMixed {
                        EntryDetailChips(choices: Kind.allCases, selection: kind, title: \.rawValue) { kind = $0 }
                            .textCase(nil)
                            .sensoryFeedback(.selection, trigger: kind)
                    }
                }
            }
            if !response.isEmpty { SearchAttribution().listRowBackground(Color.clear) }
        default: EmptyView()
        }
    }

    private func foods(in response: FoodSearchResponse) -> [DatabaseSearchResult] {
        switch kind {
        case .all: response.all
        case .common: response.common
        case .branded: response.branded
        }
    }

    @ViewBuilder private var message: some View {
        switch phase {
        case .idle where recents.isEmpty && picks.isEmpty:
            ContentUnavailableView("Search Foods", systemImage: "magnifyingglass",
                                   description: Text("Type a food or brand to see its calories"))
        case .searching: ProgressView("Searching...")
        case .results(let response) where response.isEmpty:
            ContentUnavailableView("No results found", systemImage: "magnifyingglass", description: Text("Try a different search term"))
        case .failed(let message): ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
        default: EmptyView()
        }
    }

    private func rows(_ results: [DatabaseSearchResult]) -> some View {
        ForEach(Array(results.enumerated()), id: \.offset) { _, result in
            SearchResultRow(pick: SearchPick(result), isSelected: picks.contains { $0.isSameFood(as: result) }) {
                prepare(result) { detail = $0 }
            } onToggle: {
                UIApplication.shared.endEditing()
                if picks.contains(where: { $0.isSameFood(as: result) }) {
                    picks.removeAll { $0.isSameFood(as: result) }
                } else {
                    prepare(result) { picks.append($0) }
                }
            }
        }
    }

    private func buttonTitle(for pick: SearchPick) -> String {
        if picks.contains(where: { $0.id == pick.id }) { return "Update" }
        return picks.isEmpty ? "Add" : "Add to Selection"
    }

    private func finish(_ pick: SearchPick) {
        if let index = picks.firstIndex(where: { $0.id == pick.id }) {
            picks[index] = pick
        } else if picks.isEmpty {
            return log([pick])
        } else {
            picks.append(pick)
        }
        detail = nil
    }

    private func log(_ picks: [SearchPick]) {
        guard let addMealIngredient else { return run { try await session.log(picks, on: date) } }
        picks.forEach { addMealIngredient($0.mealItem) }
        dismiss()
    }

    /// The store waits for the server after the local delete, so this does not block the list.
    private func deleteMeal(id: String) {
        mealDeletes += 1
        Task {
            do { try await LibraryStore(session: session)?.deleteMeal(id: id) } catch {
                Self.logger.error("Could not delete a meal: \(error.localizedDescription)")
            }
        }
    }

    /// Closes the sheet when the work is done.
    private func run(_ work: @escaping () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await work()
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
    }

    /// Foods logged by older versions have no servings yet.
    private func prepare(_ result: DatabaseSearchResult, then use: @escaping (SearchPick) -> Void) {
        guard result.source == .fs, result.fsServings?.isEmpty != false, let foodId = result.foodId, let client = session.backend?.client
        else { return use(SearchPick(result)) }
        isBusy = true
        Task {
            var result = result
            result.fsServings = await FoodSearchAPI(client: client).detail(foodId: foodId)
            isBusy = false
            use(SearchPick(result))
        }
    }

    private func search() async {
        guard tab == .search else { return }
        guard trimmedQuery.utf16.count >= 2 else { return phase = .idle }
        // The task also restarts when the list comes back from a detail screen.
        if case .results(let response) = phase, response.query == trimmedQuery { return }
        phase = .searching
        do {
            try await Task.sleep(for: .milliseconds(400))
            guard let client = session.backend?.client else { return phase = .failed("Something went wrong") }
            let response = try await FoodSearchAPI(client: client).search(query: trimmedQuery)
            try Task.checkCancellation()
            phase = .results(response)
        } catch {
            if !Task.isCancelled { phase = .failed(Self.message(for: error)) }
        }
    }

    private static func message(for error: any Error) -> String {
        switch error as? FoodSearchAPIError {
        case .rateLimit: "Rate limit exceeded. Please try again later."
        case .network: "Network error. Check your connection"
        case .other(let message, _): message
        default: "Something went wrong"
        }
    }

    private func loadRecents() {
        do {
            let entries = try modelContext.fetch(FetchDescriptor<FoodEntryRecord>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
            recents = EntryBuilders.recentSearches(in: entries.lazy.map(\.value), clearedAt: try SettingsStore(session: session)?.current().recentlyLoggedClearedAt)
        } catch { Self.logger.error("Could not load the recent foods: \(error.localizedDescription)") }
    }

    private func clearRecents() {
        guard let defaults = session.services?.defaults else { return }
        do {
            var settings = try AppSettings.load(from: defaults)
            settings.recentlyLoggedClearedAt = .now
            try settings.save(to: defaults)
            recents = []
        } catch { errorMessage = error.localizedDescription }
    }
}

private extension FoodSearchResponse {
    var isEmpty: Bool { common.isEmpty && branded.isEmpty }
}
