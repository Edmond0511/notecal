import NoteCalKit
import os
import SwiftUI

/// Stays on the photo while the AI reads it, then shows the food to add.
struct FoodPhotoReview: View {
    enum Phase: Equatable { case reading, found(FoodPhotoResult), notFood, failed(String) }

    private static let logger = Logger(subsystem: "NoteCal", category: "photo")

    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let date: DayKey
    /// A library photo may still have to download.
    let load: () async throws -> UIImage?
    let onRetake: () -> Void
    let onFinish: () -> Void
    @State private var photo: UIImage?
    @State private var phase = Phase.reading
    @State private var attempt = 0
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            CameraHeader(title: "Snap Food", onClose: onRetake)
            Spacer(minLength: 16)
            FoodPhotoPanel(phase: phase, onAdd: add, onRetake: onRetake) { attempt += 1 }
                .disabled(isSaving)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: 560)
        }
        .frame(maxWidth: .infinity)
        .background { picture.ignoresSafeArea() }
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: phase)
        .task(id: attempt) { await read() }
        .searchErrorAlert($errorMessage)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: phase) { _, new in
            if case .found = new { true } else { false }
        }
    }

    private var picture: some View {
        Color.black.overlay {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit()
                    .overlay { if phase == .reading, !reduceMotion { LightSweep().transition(.opacity) } }
                    .accessibilityLabel("Your photo")
            }
        }
    }

    private func read() async {
        phase = .reading
        do {
            if photo == nil { photo = try await load() }
            guard let photo else { throw CocoaError(.fileReadCorruptFile) }
            phase = .found(try await session.readFood(in: photo))
        } catch {
            guard !Task.isCancelled else { return }
            Self.logger.error("Could not read a photo: \(String(describing: error))")
            phase = Self.phase(for: error)
        }
    }

    private static func phase(for error: any Error) -> Phase {
        switch error as? NutritionAPIError {
        case .notFood: .notFood
        case .rateLimit(.minuteLimit, _, _, _, _, _): .failed("Slow down. Try again in a minute")
        case .rateLimit: .failed("Daily AI limit reached. Try again tomorrow")
        default: .failed("Couldn't read this photo")
        }
    }

    private func add(_ result: FoodPhotoResult) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await session.log(result, on: date)
                onFinish()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

/// A soft band of light that passes down the photo.
private struct LightSweep: View {
    private static let period = 2.6

    var body: some View {
        TimelineView(.animation) { timeline in
            let y = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period * 1.6 - 0.45
            LinearGradient(colors: [.white.opacity(0), .white.opacity(0.4), .white.opacity(0)],
                           startPoint: UnitPoint(x: 0.5, y: y), endPoint: UnitPoint(x: 0.5, y: y + 0.3))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
