import Foundation
import Supabase

public enum BarcodeAPIError: Error, Equatable {
    case notFound(barcode: String)
    case tooManyRequests
    case network
    case lookupFailed
}

public struct BarcodeAPI: Sendable {
    private let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    public func lookup(barcode: String) async throws -> BarcodeProduct {
        let data = try await client.invokeFunction("barcode-lookup", body: ["barcode": .string(barcode)]) { Self.map($0, barcode: barcode) }
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw BarcodeAPIError.lookupFailed }
        guard let servings = body["servings"] as? [Any], !servings.isEmpty else { throw BarcodeAPIError.notFound(barcode: barcode) }
        guard var product = try? NoteCalJSON.decoder.decode(BarcodeProduct.self, from: data) else { throw BarcodeAPIError.lookupFailed }
        if product.brand?.isEmpty == true { product.brand = nil }
        if product.imageUrl?.isEmpty == true { product.imageUrl = nil }
        return product
    }

    private static func map(_ error: any Error, barcode: String) -> BarcodeAPIError {
        switch error {
        case FunctionsError.httpError(let status, let data):
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if status == 404 || body?["error"] as? String == "not_found" { return .notFound(barcode: barcode) }
            return status == 429 ? .tooManyRequests : .lookupFailed
        case is URLError: return .network
        default: return .lookupFailed
        }
    }
}

extension SupabaseClient {
    /// Returns the raw body so callers can tell a malformed reply from a failed request.
    func invokeFunction(_ name: String, body: [String: AnyJSON]? = nil, mapError: (any Error) -> any Error) async throws -> Data {
        do {
            return try await functions.invoke(name, options: body.map { .init(body: $0) } ?? .init()) { data, _ in data }
        } catch {
            throw Task.isCancelled ? CancellationError() : mapError(error)
        }
    }
}
