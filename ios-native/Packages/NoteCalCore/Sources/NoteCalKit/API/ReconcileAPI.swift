import Foundation
import Supabase

public struct ReconcileAPI: Sendable {
    private let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    /// True means the server now matches RevenueCat, not that the user is Pro.
    public func reconcile() async -> Bool {
        do {
            try await client.functions.invoke("subscription-reconcile", options: .init(method: .post, body: [String: String]()))
            return true
        } catch {
            // Fails safe like RN: the RevenueCat webhook remains the primary path.
            return false
        }
    }
}
