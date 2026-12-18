import Foundation
import Supabase

public enum AuthProvider: String, Equatable, Sendable {
    case email, google, apple
}

public struct PrecheckResult: Equatable, Sendable {
    public var exists: Bool
    public var providers: [AuthProvider]
}

public struct PrecheckAPI: Sendable {
    private let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    public func precheck(email: String) async -> PrecheckResult {
        let failOpen = PrecheckResult(exists: false, providers: [])
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard email.contains("@") else { return failOpen }
        do {
            let data = try await client.functions.invoke("auth-precheck", options: .init(body: ["email": email])) { data, _ in data }
            guard let body = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return failOpen }
            let providers = body["providers"] as? [Any] ?? []
            return PrecheckResult(
                exists: body["exists"] as? Bool ?? false,
                providers: providers.compactMap { ($0 as? String).flatMap(AuthProvider.init) }
            )
        } catch {
            // Precheck is a UX nicety; the real sign-up call still catches collisions.
            return failOpen
        }
    }
}
