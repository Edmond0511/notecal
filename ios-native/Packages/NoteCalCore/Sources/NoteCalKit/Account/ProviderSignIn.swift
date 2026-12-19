import Foundation
import Observation

@MainActor @Observable public final class ProviderSignIn {
    public private(set) var loading: AuthProvider?
    public private(set) var error: String?

    public init() {}

    /// True when `work` succeeds. A `CancellationError` means the user backed out, so it shows no error.
    public func run(_ provider: AuthProvider, _ work: () async throws -> Void) async -> Bool {
        guard loading == nil else { return false }
        loading = provider
        error = nil
        defer { loading = nil }
        do {
            try await work()
            return true
        } catch is CancellationError {
            return false
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}
