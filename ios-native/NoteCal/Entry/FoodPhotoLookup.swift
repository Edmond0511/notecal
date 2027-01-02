import NoteCalKit
import UIKit

extension AppSession {
    /// The food the AI saw in a photo, not saved yet.
    func readFood(in photo: UIImage, for date: DayKey) async throws -> Entry {
        guard let client = backend?.client else { throw CocoaError(.featureUnsupported) }
        guard let jpeg = await photo.foodPhotoJPEG() else { throw CocoaError(.fileReadCorruptFile) }
        try Task.checkCancellation()
        let response = try await askAI(count: \.freeEntries) {
            try await NutritionAPI(client: client).resolvePhoto(base64: jpeg.base64EncodedString(), mimeType: "image/jpeg")
        }
        // Items that come with errors are zeroed placeholders.
        guard response.errors?.isEmpty != false else { throw NutritionAPIError.invalidResponse }
        guard !response.resolved.isEmpty else { throw NutritionAPIError.notFood }
        return EntryBuilders.entry(fromPhoto: response.resolved, totals: response.totals, entryId: RecordIDs.shared.next(), date: date, now: .now)
    }

    func log(_ entry: Entry) async throws {
        guard let store = EntryStore(session: self) else { throw CocoaError(.featureUnsupported) }
        var entry = entry
        (entry.createdAt, entry.updatedAt) = (.now, .now)
        try await store.addResolved(entry)
    }
}
