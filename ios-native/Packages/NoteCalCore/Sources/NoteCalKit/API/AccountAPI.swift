import Foundation
import Supabase

public enum AccountAPIError: LocalizedError, Equatable {
    /// A 2xx reply whose body reports a failure, so the account still exists.
    case server(message: String)
    case network
    case other(message: String, status: Int?)

    public var errorDescription: String? {
        switch self {
        case .server(let message), .other(let message, _): message
        case .network: "Network error. Check your connection."
        }
    }
}

public struct AccountAPI: Sendable {
    private let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    /// `appleCode` lets the server disconnect the app from the user's Apple Account.
    public func deleteAccount(appleCode: String? = nil) async throws {
        let data = try await client.invokeFunction("account-delete", body: appleCode.map { ["appleCode": .string($0)] }, mapError: Self.map)
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if let error = body?["error"], !(error is NSNull) {
            throw AccountAPIError.server(message: error as? String ?? "\(error)")
        }
    }

    private static func map(_ error: any Error) -> AccountAPIError {
        if error is URLError { return .network }
        guard case FunctionsError.httpError(let status, _) = error else { return .other(message: error.localizedDescription, status: nil) }
        return .other(message: error.localizedDescription, status: status)
    }
}
