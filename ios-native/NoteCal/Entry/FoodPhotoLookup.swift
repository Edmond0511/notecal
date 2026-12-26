import NoteCalKit
import UIKit

/// The food the AI saw in a photo.
struct FoodPhotoResult: Equatable {
    let items: [FoodItem]
    let totals: Macros

    var name: String { items.map(\.label).joined(separator: ", ") }
}

extension AppSession {
    func readFood(in photo: UIImage) async throws -> FoodPhotoResult {
        guard let client = backend?.client else { throw CocoaError(.featureUnsupported) }
        guard let jpeg = await photo.foodPhotoJPEG() else { throw CocoaError(.fileReadCorruptFile) }
        try Task.checkCancellation()
        let response = try await NutritionAPI(client: client).resolvePhoto(base64: jpeg.base64EncodedString(), mimeType: "image/jpeg")
        // Items that come with errors are zeroed placeholders.
        guard response.errors?.isEmpty != false else { throw NutritionAPIError.invalidResponse }
        guard !response.resolved.isEmpty else { throw NutritionAPIError.notFood }
        return FoodPhotoResult(items: response.resolved, totals: response.totals)
    }

    func log(_ result: FoodPhotoResult, on date: DayKey) async throws {
        guard let store = EntryStore(session: self) else { throw CocoaError(.featureUnsupported) }
        try await store.addResolved(EntryBuilders.entry(
            fromPhoto: result.items, totals: result.totals, entryId: RecordIDs.shared.next(), date: date, now: .now))
    }
}
