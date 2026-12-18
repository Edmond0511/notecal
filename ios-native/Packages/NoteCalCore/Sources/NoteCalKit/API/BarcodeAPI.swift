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

    /// Nil only when the product has no servings, which `lookup` never returns.
    public static func toFoodItem(product: BarcodeProduct, entryId: String, servingId: String? = nil) -> FoodItem? {
        let servings = product.servings
        guard let serving = servings.first(where: { $0.servingId == servingId })
            ?? servings.first(where: { $0.metricUnit == "g" })
            ?? servings.first
        else { return nil }
        let brand = product.brand.map { " (\($0))" } ?? ""
        let query = product.name.addingPercentEncoding(withAllowedCharacters: uriComponentAllowed) ?? ""
        return FoodItem(
            id: "\(entryId)-barcode-0", entryId: entryId, label: product.name, brand: product.brand,
            qty: serving.metricAmount ?? 0, unit: serving.metricUnit ?? "serving",
            source: .fs, sourceId: product.foodId, macros: serving.macros, originalMacros: serving.macros, confidence: 0.95,
            citations: [Citation(provider: "FatSecret", url: "https://www.fatsecret.com/calories-nutrition/search?q=\(query)")],
            reasoning: NutritionReasoning(
                interpretation: "Scanned barcode \(product.barcode)\(brand)\n• Nutrition data from FatSecret database\n• Serving: \(serving.description)",
                assumptions: [],
                dataSource: "[Powered by fatsecret Platform API](https://platform.fatsecret.com)"
            ),
            barcode: product.barcode, fsServings: servings, fsSelectedServingId: serving.servingId
        )
    }

    /// The characters JS `encodeURIComponent` leaves alone.
    private static let uriComponentAllowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")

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
