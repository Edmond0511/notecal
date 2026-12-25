#if DEBUG
import Auth
@testable import NoteCalKit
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

    var isPro = true
    @State private var session: AppSession?

    var body: some View {
        if let session, let container = session.container {
            HomeView().environment(session).modelContainer(container)
        } else {
            SplashPlaceholder().task {
                let session = AppSession(dependencies: Self.dependencies(isPro: isPro))
                try? await session.launch()
                try? await GoalsStore(session: session)?.setManualTargets(ManualTargets(kcal: 2000, protein: 150, fat: 65, carbs: 200))
                try? await EntryStore(session: session)?.applyDocument(date: DayKeys.key(for: .now), content: Self.note)
                self.session = session
            }
        }
    }

    private static func dependencies(isPro: Bool) -> AppSession.Dependencies {
        let name = "HomePreview-\(UUID().uuidString)", directory = URL.temporaryDirectory.appending(path: name)
        return .init(
            importRN: { _, _ in },
            makeBackend: {
                .init(client: PreviewSearch.client, auth: PreviewAuth(), sync: PreviewRemote(), photos: PreviewRemote(), nutrition: PreviewNutrition(),
                      reconcile: { true }, deleteAccount: {})
            },
            stores: UserStores(directory: directory, suitePrefix: name), deviceDefaults: UserDefaults(suiteName: name)!,
            revenueCatKey: "preview", purchases: PreviewPurchases(isPro: isPro), health: HealthClient(), photoStore: PhotoStore(directory: directory),
            reminders: ReminderScheduler(), forgetGoogleAccount: {}, network: SystemNetworkMonitor(), sleep: { try await Task.sleep(for: $0) }
        )
    }
}

private struct PreviewAuth: SessionAuth {
    let currentUser: User? = User(id: UUID(), appMetadata: [:], userMetadata: [:], aud: "", createdAt: .now, updatedAt: .now)
    let changes = AsyncStream<Void> { _ in }
    func signOut() async throws {}
}

private struct PreviewRemote: SyncRemote, PhotoStorage {
    func upsert<Row: Encodable & Sendable>(_ rows: [Row], into table: SyncTable, onConflict: String) async throws {}
    func setDeletedAt(_ date: Date, in table: SyncTable, match: [String: String]) async throws {}
    func fetchChanged<Row: Decodable & Sendable>(_ type: Row.Type, table: SyncTable, since: Date?, userID: String) async throws -> [Row] { [] }
    func fetchGoals(userID: String) async throws -> UserGoalsRow? { nil }
    func sessionUserID() async throws -> String { throw URLError(.notConnectedToInternet) }
    func upload(_ jpeg: Data, to path: String) async throws {}
    func download(_ path: String) async throws -> Data { Data() }
    func remove(_ paths: [String]) async throws {}
}

/// Answers food searches with samples and fails every other request.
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
        ("Banana Bread", nil, "1 slice", 60, Macros(kcal: 196, protein: 2.6, fat: 6.3, carbs: 32.8)),
        ("Banana Chips", nil, "1 oz", 28, Macros(kcal: 147, protein: 0.7, fat: 9.5, carbs: 16.6)),
        ("Chicken Breast", nil, "100 g", 100, Macros(kcal: 165, protein: 31, fat: 3.6, carbs: 0)),
        ("Banana Greek Yogurt", "Sample Dairy", "1 cup", 150, Macros(kcal: 130, protein: 12, fat: 2, carbs: 17)),
        ("Banana Nut Granola Bar", "Sample Foods", "1 bar", 40, Macros(kcal: 180, protein: 4, fat: 8, carbs: 24)),
    ]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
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
        let body = Response(common: results.filter { $0.brand == nil }, branded: results.filter { $0.brand != nil }, query: query, cached: false)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: (try? NoteCalJSON.encoder.encode(body)) ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    private struct Response: Encodable {
        let common: [DatabaseSearchResult], branded: [DatabaseSearchResult], query: String, cached: Bool
    }
}

/// Text with "bad" fails. The names are saved answers from the real model, so previews never spend Gemini credits.
private struct PreviewNutrition: NutritionResolving {
    private static let names = [
        "chick-fil-a": "Chick-fil-A spicy deluxe sandwich", "2 eggs": "Scrambled eggs and toast",
        "chipotle": "Chipotle chicken bowl", "pepperoni": "Pepperoni pizza and wings",
    ]

    func resolve(text: String, onSources: @escaping @Sendable ([LookupSource]) async -> Void) async throws -> NutritionResolveResponse {
        try await Task.sleep(for: .seconds(1.5))
        await onSources([LookupSource(host: "a.example"), LookupSource(host: "b.example")])
        return try await resolve(text: text)
    }

    func resolve(text: String) async throws -> NutritionResolveResponse {
        try await Task.sleep(for: .seconds(0.6))
        let macros = Macros(kcal: Double(text.count) * 20, protein: 6, fat: 5, carbs: 12)
        let item = FoodItem(id: "", entryId: "", label: text, qty: 118, unit: "g", source: .ai, sourceId: "", macros: macros, confidence: 0.9,
                            reasoning: NutritionReasoning(
                                interpretation: "A usual serving of \(text).", assumptions: ["Prepared the usual way", "No extra sauce or sides"],
                                portionNotes: "Counted as one serving.", dataSource: "[USDA](https://fdc.nal.usda.gov/)",
                                confidenceExplanation: "High confidence, matched in USDA FoodData Central",
                                confidenceAnalysis: "The numbers were matched to “Bananas, raw” in USDA FoodData Central. You gave no amount, so 118 g was assumed.\n\nA match like this scores at least 90%, even when the amount is assumed. Next time, add the weight."),
                            commonPortions: [CommonPortion(label: "1 medium", grams: 118), CommonPortion(label: "1 large", grams: 136),
                                             CommonPortion(label: "1 cup sliced", grams: 150), CommonPortion(label: "100g", grams: 100)])
        return NutritionResolveResponse(resolved: [item], totals: macros, errors: text.contains("bad") ? ["failed"] : nil,
                                        mealName: Self.names.first { text.contains($0.key) }?.value)
    }
}

private final class PreviewPurchases: PurchasesClient {
    private let customer: ProCustomer
    let customerUpdates = AsyncStream<ProCustomer> { _ in }

    init(isPro: Bool) { customer = ProCustomer(pro: isPro ? ProEntitlement() : nil) }

    func configure(apiKey: String) {}
    func logIn(userID: String) async throws -> ProCustomer { customer }
    func logOut() async throws {}
    func customerInfo(forceFetch: Bool) async throws -> ProCustomer { customer }
    func restorePurchases() async throws -> ProCustomer { customer }
    func purchase(_ package: ProPackage) async throws -> ProCustomer? { nil }
    func currentOffering() async throws -> [ProPackage]? { nil }
    func isEligibleForTrial(productID: String) async -> Bool { false }
}

#Preview("Pro") { HomePreview() }
#Preview("Free") { HomePreview(isPro: false) }
#endif
