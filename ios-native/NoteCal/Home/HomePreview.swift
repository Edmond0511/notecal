#if DEBUG
import Auth
@testable import NoteCalKit
import os
import Supabase
import SwiftData
import SwiftUI

/// Home with a signed-in user, a seeded temporary store and a fake nutrition lookup. Nothing reaches a server.
struct HomePreview: View {
    private static let note = """
    banana
    big mac and a banana
    chick-fil-a spicy deluxe chicken sandwich no pickles
    had like 2 eggs scrambled w butter + toast n some oj
    chipotle bowl chicken white rice black beans corn salsa guac no cheese
    """

    private static let saved = ["Banana", "Orange juice (OJ)", "Big Mac", "Scrambled eggs and toast", "Chipotle chicken burrito bowl"]

    /// `-free-used 10` shows Home without Pro, after 10 free entries. `-free-used 0 -empty-note` shows the free entries tip.
    var freeUsed = UserDefaults.standard.string(forKey: "free-used").flatMap(Int.init)
    @State private var session: AppSession?

    var body: some View {
        if let session, let container = session.container {
            HomeView(listener: ScriptedListener()).environment(session).modelContainer(container)
        } else {
            SplashPlaceholder().task {
                let session = AppSession(dependencies: Self.dependencies(freeUsed: freeUsed))
                try? await session.launch()
                try? await GoalsStore(session: session)?.setManualTargets(ManualTargets(kcal: 2000, protein: 150, fat: 65, carbs: 200))
                if !CommandLine.arguments.contains("-empty-note") {
                    try? await EntryStore(session: session)?.applyDocument(date: DayKeys.key(for: .now), content: Self.note)
                }
                if !CommandLine.arguments.contains("-voice-tip") { session.updateVoiceTip { $0.isDone = true } }
                self.session = session
                // Not in this task, which ends with the splash screen.
                Task { await Self.saveFoods(session) }
            }
        }
    }

    private static func saveFoods(_ session: AppSession) async {
        for text in saved {
            guard let answer = try? await PreviewNutrition().resolve(text: text) else { continue }
            let entry = Entry(id: text, date: "", rawText: text, inlineKcal: answer.totals.kcal, status: .ok, items: answer.resolved, createdAt: .now, updatedAt: .now)
            try? await LibraryStore(session: session)?.saveEntry(entry)
        }
    }

    private static func dependencies(freeUsed: Int?) -> AppSession.Dependencies {
        let name = "HomePreview-\(UUID().uuidString)", directory = URL.temporaryDirectory.appending(path: name)
        return .init(
            importRN: { _, _ in },
            makeBackend: {
                .init(client: PreviewSearch.client, auth: PreviewAuth(), sync: PreviewRemote(), photos: PreviewRemote(), nutrition: PreviewNutrition(),
                      reconcile: { true }, deleteAccount: { _ in }, freeEntries: { freeUsed.map { FreeEntries(used: $0, limit: 10) } })
            },
            stores: UserStores(directory: directory, suitePrefix: name), deviceDefaults: UserDefaults(suiteName: name)!,
            revenueCatKey: "preview", purchases: PreviewPurchases(isPro: freeUsed == nil), health: HealthClient(), photoStore: PhotoStore(directory: directory),
            reminders: ReminderScheduler(), forgetGoogleAccount: {}, network: SystemNetworkMonitor(), sleep: { try await Task.sleep(for: $0) }
        )
    }
}

/// Speaks one entry word by word, because the simulator may have no microphone.
private final class ScriptedListener: SpeechListening {
    private static let words = ["chicken", "burrito", "bowl", "with", "extra", "guac"]
    private let isFinished = OSAllocatedUnfairLock(initialState: false)

    func listen() -> AsyncThrowingStream<SpeechEvent, any Error> {
        isFinished.withLock { $0 = false }
        let (stream, events) = AsyncThrowingStream.makeStream(of: SpeechEvent.self)
        let run = Task {
            try await Task.sleep(for: .seconds(0.6))
            events.yield(.listening)
            var (words, fresh, ticks) = (Self.words[...], "", 0)
            while !isFinished.withLock({ $0 }) {
                try await Task.sleep(for: .milliseconds(50))
                events.yield(.level(.random(in: 0.3...1)))
                ticks += 1
                guard ticks.isMultiple(of: 7), let next = words.popFirst() else { continue }
                events.yield(.text(fresh, isFinal: true))
                events.yield(.text(next, isFinal: false))
                fresh = next
            }
            events.yield(.text(fresh, isFinal: true))
            events.finish()
        }
        events.onTermination = { _ in run.cancel() }
        return stream
    }

    func finish() async { isFinished.withLock { $0 = true } }
}

private struct PreviewAuth: SessionAuth {
    let currentUser: User? = User(id: UUID(), appMetadata: [:], userMetadata: [:], aud: "", createdAt: .now, updatedAt: .now)
    let changes = AsyncStream<Void> { _ in }
    func signOut() async throws {}
}

private struct PreviewRemote: SyncRemote, PhotoStorage {
    func upsert<Row: Encodable & Sendable>(_ rows: [Row], into table: SyncTable, onConflict: String) async throws {}
    func setDeletedAt(_ date: Date, in table: SyncTable, match: [String: String]) async throws {}
    func fetchChanged<Row: Decodable & Sendable>(_ type: Row.Type, table: SyncTable, since: Date?, userID: String) async throws -> ChangedRows<Row> { ChangedRows() }
    func fetchGoals(userID: String) async throws -> UserGoalsRow? { nil }
    func sessionUserID() async throws -> String { throw URLError(.notConnectedToInternet) }
    func upload(_ jpeg: Data, to path: String) async throws {}
    func download(_ path: String) async throws -> Data { Data() }
    func remove(_ paths: [String]) async throws {}
}

/// Answers food searches and photos with samples and fails every other request.
private final class PreviewSearch: URLProtocol {
    static var client: SupabaseClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PreviewSearch.self]
        let config = NoteCalConfig(supabaseURL: URL(string: "https://preview.invalid")!, supabaseAnonKey: "preview",
                                   revenueCatKey: "", googleIOSClientID: "", googleWebClientID: "")
        return SupabaseProvider.makeClient(config: config, session: URLSession(configuration: configuration))
    }

    private static let foods: [(name: String, brand: String?, serving: String, grams: Double, macros: Macros)] = [
        ("Banana", nil, "1 medium", 118, Macros(kcal: 105, protein: 1.3, fat: 0.4, carbs: 27)),
        ("Banana Greek Yogurt", "Sample Dairy", "1 cup", 150, Macros(kcal: 130, protein: 12, fat: 2, carbs: 17)),
        ("Banana Bread", nil, "1 slice", 60, Macros(kcal: 196, protein: 2.6, fat: 6.3, carbs: 32.8)),
        ("Banana Chips", nil, "1 oz", 28, Macros(kcal: 147, protein: 0.7, fat: 9.5, carbs: 16.6)),
        ("Chicken Breast", nil, "100 g", 100, Macros(kcal: 165, protein: 31, fat: 3.6, carbs: 0)),
        ("Banana Nut Granola Bar", "Sample Foods", "1 bar", 40, Macros(kcal: 180, protein: 4, fat: 8, carbs: 24)),
    ]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        if request.url?.lastPathComponent == "nutrition-resolve" { return answerPhoto() }
        guard request.url?.lastPathComponent == "food-search", let stream = request.httpBodyStream else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        stream.open()
        defer { stream.close() }
        let query = ((try? JSONSerialization.jsonObject(with: stream)) as? [String: Any])?["query"] as? String ?? ""
        let results = Self.foods.enumerated().filter { $0.element.name.localizedCaseInsensitiveContains(query) }.map { index, food in
            let serving = FatSecretServing(servingId: "\(index)", description: food.serving, metricAmount: food.grams, metricUnit: "g", macros: food.macros)
            return DatabaseSearchResult(foodId: "\(index)", source: .fs, name: food.name, brand: food.brand, fsServings: [serving])
        }
        let body = Response(common: results.filter { $0.brand == nil }, branded: results.filter { $0.brand != nil }, query: query, cached: false,
                            order: results.compactMap(\.foodId))
        answer(body)
    }

    private func answerPhoto() {
        Thread.sleep(forTimeInterval: 4)
        let foods: [(String, Double, Macros)] = [
            ("Salmon", 120, Macros(kcal: 230, protein: 25, fat: 14, carbs: 0)), ("White Rice", 180, Macros(kcal: 240, protein: 4, fat: 0, carbs: 53)),
            ("Avocado", 100, Macros(kcal: 170, protein: 9, fat: 8, carbs: 18)),
        ]
        let items = foods.map { name, grams, macros in
            let reasoning = NutritionReasoning(interpretation: "\(name) in a poke bowl.", assumptions: ["Judged from the size of the bowl"],
                                               dataSource: "[USDA](https://fdc.nal.usda.gov/food/1)")
            return FoodItem(id: "", entryId: "", label: name, qty: grams, unit: "g", source: .ai, sourceId: "", macros: macros, confidence: 0.75, reasoning: reasoning)
        }
        answer(NutritionResolveResponse(resolved: items, totals: Macros(kcal: 640, protein: 38, fat: 22, carbs: 71), errors: nil))
    }

    private func answer(_ body: some Encodable) {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: (try? NoteCalJSON.encoder.encode(body)) ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    private struct Response: Encodable {
        let common: [DatabaseSearchResult], branded: [DatabaseSearchResult], query: String, cached: Bool, order: [String]
    }
}

private final class PreviewPurchases: PurchasesClient {
    private static let offering = [
        ProPackage(id: "$rc_annual", productID: ProProductID.yearly, price: 39.99, priceString: "$39.99", currencyCode: "USD",
                   introOffer: .init(price: 0, priceString: "$0.00", periodNumberOfUnits: 7, periodUnit: "DAY")),
        ProPackage(id: "$rc_monthly", productID: ProProductID.monthly, price: 9.99, priceString: "$9.99", currencyCode: "USD"),
    ]

    private var customer: ProCustomer
    let customerUpdates = AsyncStream<ProCustomer> { _ in }

    init(isPro: Bool) { customer = ProCustomer(pro: isPro ? ProEntitlement() : nil) }

    func configure(apiKey: String) {}
    func logIn(userID: String) async throws -> ProCustomer { customer }
    func logOut() async throws {}
    func customerInfo(forceFetch: Bool) async throws -> ProCustomer { customer }
    func restorePurchases() async throws -> ProCustomer { customer }
    func purchase(_ package: ProPackage) async throws -> ProCustomer? {
        customer = ProCustomer(pro: ProEntitlement())
        return customer
    }

    func currentOffering() async throws -> [ProPackage]? { Self.offering }
    func isEligibleForTrial(productID: String) async -> Bool { true }
}

#Preview("Pro") { HomePreview() }
#Preview("Free") { HomePreview(freeUsed: 10) }
#endif
