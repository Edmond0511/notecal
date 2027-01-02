import NoteCalKit
import os
import SwiftUI

/// Stays on the photo while the AI reads it, then shows the food to add.
struct FoodPhotoReview: View {
    enum Phase: Equatable { case reading, found(Entry), notFood, failed(String) }

    private static let logger = Logger(subsystem: "NoteCal", category: "photo")

    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let date: DayKey
    /// A library photo may still have to download.
    let load: () async throws -> UIImage?
    let onRetake: () -> Void
    let onClose: () -> Void
    let onFinish: () -> Void
    @State private var photo: UIImage?
    @State private var phase = Phase.reading
    @State private var attempt = 0
    @State private var showsDetails = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var showsPaywall = false

    var body: some View {
        VStack(spacing: 0) {
            CameraCloseButton(action: onClose).opacity(showsDetails ? 0 : 1).disabled(showsDetails)
            Spacer(minLength: 16)
        }
        .frame(maxWidth: .infinity)
        .background { picture.ignoresSafeArea() }
        .animation(.easeInOut(duration: 0.25), value: showsDetails)
        .task(id: attempt) { await read() }
        .sheet(isPresented: .constant(true)) {
            FoodPhotoPanel(phase: phase, showsDetails: $showsDetails, onChange: change, onAdd: add, onRetake: onRetake) { attempt += 1 }
                .disabled(isSaving)
                .searchErrorAlert($errorMessage)
                .fullScreenCover(isPresented: $showsPaywall) {
                    PaywallView(ranOut: true) {
                        showsPaywall = false
                        if session.canUseAI { attempt += 1 }
                    }
                }
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: isFound) { _, isFound in isFound }
    }

    private var isFound: Bool { if case .found = phase { true } else { false } }

    private var picture: some View {
        Color.black.overlay {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit()
                    .overlay { if phase == .reading, !reduceMotion { LightSweep().transition(.opacity) } }
                    .accessibilityLabel("Your photo")
            }
        }
        .overlay { Color.black.opacity(showsDetails ? 0.25 : 0) }
        .onTapGesture { showsDetails = false }
    }

    private func read() async {
        do {
            if photo == nil {
                phase = .reading
                photo = try await load()
            }
            guard let photo else { throw CocoaError(.fileReadCorruptFile) }
            guard session.canUseAI else { return runOut() }
            phase = .reading
            phase = .found(try await session.readFood(in: photo, for: date))
        } catch {
            guard !Task.isCancelled else { return }
            Self.logger.error("Could not read a photo: \(String(describing: error))")
            if case NutritionAPIError.entitlementRequired = error, !session.canUseAI { return runOut() }
            phase = Self.phase(for: error)
        }
    }

    private func runOut() {
        phase = .failed("You've used your free entries")
        showsPaywall = true
    }

    private static func phase(for error: any Error) -> Phase {
        switch error as? NutritionAPIError {
        case .notFood: .notFood
        case .rateLimit(.minuteLimit, _, _, _, _, _): .failed("Slow down. Try again in a minute")
        case .rateLimit: .failed("Daily AI limit reached. Try again tomorrow")
        default: .failed("Couldn't read this photo")
        }
    }

    /// Edits stay here until Add, which saves them.
    private func change(_ edit: (inout Entry) -> Void) {
        guard case .found(var entry) = phase else { return }
        edit(&entry)
        phase = .found(entry)
    }

    private func add(_ entry: Entry) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await session.log(entry)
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
