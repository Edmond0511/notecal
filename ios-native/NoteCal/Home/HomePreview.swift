#if DEBUG
import Auth
@testable import NoteCalKit
import SwiftData
import SwiftUI

/// Home with a signed-in user, a seeded temporary store and a fake nutrition lookup. Nothing reaches a server.
struct HomePreview: View {
    private static let note = """
    - 2 scrambled eggs with butter
    - grilled salmon, 180g
    - iced latte with oat milk, 16oz
    - handful of almonds
    - big mac
    - leftover chicken pad thai, half
    """

    var isPro = true
    @State private var session: AppSession?

    var body: some View {
        if let session, let container = session.container {
            HomeView().environment(session).modelContainer(container)
        } else {
            ProgressView().task {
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
                .init(auth: PreviewAuth(), sync: PreviewRemote(), photos: PreviewRemote(), nutrition: PreviewNutrition(),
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

/// Stand-in sources until the server reports the ones it checked.
@MainActor enum PreviewSources {
    private static let isOn = ProcessInfo.processInfo.arguments.contains("-preview-home")
    private static let all: [LookupSource] = [.starbucks, .usda, .fatsecret]

    static func reveal(for pill: EntryPill, in model: EntryPillModel) {
        guard isOn, pill.content == .calculating else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            model.sources = Array(all.suffix(3 - pill.offset % 3))
        }
    }
}

/// Text with "bad" fails.
private struct PreviewNutrition: NutritionResolving {
    func resolve(text: String) async throws -> NutritionResolveResponse {
        try await Task.sleep(for: .seconds(3.2))
        let macros = Macros(kcal: Double(text.count) * 20, protein: 6, fat: 5, carbs: 12)
        let item = FoodItem(id: "", entryId: "", label: text, qty: 1, unit: "serving", source: .ai, sourceId: "", macros: macros, confidence: 0.9)
        return NutritionResolveResponse(resolved: [item], totals: macros, errors: text.contains("bad") ? ["failed"] : nil)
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
