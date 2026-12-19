import NoteCalKit
import Observation
import os
import UIKit

/// Looks up and logs the photos from Snap Food. Home owns it, so it keeps running after the sheet closes.
@MainActor @Observable final class PhotoAnalysis {
    private static let logger = Logger(subsystem: "NoteCal", category: "photo")

    /// A second photo does not stop the first, or its food would be lost.
    private var running: [UUID: Task<Void, Never>] = [:]
    private var result: PhotoToastState?

    var toast: PhotoToastState? { result ?? (running.isEmpty ? nil : .analyzing) }

    func start(session: AppSession, date: DayKey, load: @escaping () async throws -> UIImage?) {
        let id = UUID()
        result = nil
        running[id] = Task {
            let outcome: PhotoToastState
            do { outcome = .added(try await Self.log(load, session: session, date: date)) } catch {
                if !Task.isCancelled { Self.logger.error("Could not analyze a photo: \(String(describing: error))") }
                outcome = .failed(Self.message(for: error))
            }
            running[id] = nil
            if !Task.isCancelled { result = outcome }
        }
    }

    /// Hides a result, or cancels what is still being analyzed.
    func dismiss() {
        if result != nil { return result = nil }
        running.values.forEach { $0.cancel() }
        running = [:]
    }

    private static func log(_ load: () async throws -> UIImage?, session: AppSession, date: DayKey) async throws -> Int {
        guard let client = session.backend?.client, let services = session.services else { throw CocoaError(.featureUnsupported) }
        guard let jpeg = try await load()?.foodPhotoJPEG() else { throw CocoaError(.fileReadCorruptFile) }
        try Task.checkCancellation()
        let response = try await NutritionAPI(client: client).resolvePhoto(base64: jpeg.base64EncodedString(), mimeType: "image/jpeg")
        // Items that come with errors are zeroed placeholders.
        guard response.errors?.isEmpty != false else { throw NutritionAPIError.invalidResponse }
        guard !response.resolved.isEmpty else { throw NutritionAPIError.notFood }
        try Task.checkCancellation()
        // Another user may have signed in meanwhile.
        guard session.services === services, let store = EntryStore(session: session) else { throw CancellationError() }
        let mode = try SettingsStore(session: session)?.current().entryMode ?? .freeform
        try await store.addResolved(EntryBuilders.entry(
            fromPhoto: response.resolved, totals: response.totals, entryId: RecordIDs.shared.next(), date: date, mode: mode, now: .now))
        return response.resolved.count
    }

    private static func message(for error: any Error) -> String {
        switch error as? NutritionAPIError {
        case .notFood: "No food items identified"
        case .rateLimit(.minuteLimit, _, _, _, _, _): "Slow down. Try again in a minute"
        case .rateLimit: "Daily AI limit reached. Try again tomorrow."
        default: "Failed to analyze photo"
        }
    }
}
