import AVFoundation
import NoteCalKit
import os
import PhotosUI
import SwiftUI

struct FoodPhotoSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let date: DayKey

    var body: some View {
        if session.subscriptions?.isPro == true {
            FoodPhotoView(date: date)
        } else {
            PaywallView { dismiss() }
        }
    }
}

private struct FoodPhotoView: View {
    private static let logger = Logger(subsystem: "NoteCal", category: "photo")

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let date: DayKey
    @State private var photo: UIImage?
    @State private var toast: PhotoToastState?
    @State private var analysis: Task<Void, Never>?
    @State private var pickedItem: PhotosPickerItem?
    @State private var showsCamera = false
    @State private var showsCameraDenied = false

    var body: some View {
        NavigationStack {
            ZStack {
                if let photo { Image(uiImage: photo).resizable().scaledToFit() } else { start }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if let toast {
                    PhotoToast(state: toast, onDismiss: closeToast).padding(.bottom, 32).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.25), value: toast)
            .navigationTitle("Snap Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .fullScreenCover(isPresented: $showsCamera) { FoodPhotoCamera { image in analyze { image } }.ignoresSafeArea() }
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            pickedItem = nil
            analyze { try await item.loadTransferable(type: Data.self).flatMap(UIImage.init) }
        }
        .alert("Camera Access", isPresented: $showsCameraDenied) {
            Button("Cancel", role: .cancel) {}
            Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
        } message: { Text("Camera access is disabled. Enable it in Settings to photograph food.") }
        .onDisappear { analysis?.cancel() }
    }

    private var start: some View {
        ContentUnavailableView {
            Label("Take a photo of your food", systemImage: "camera")
        } actions: {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo", action: openCamera).buttonStyle(.borderedProminent)
            }
            PhotosPicker("Choose from Library", selection: $pickedItem, matching: .images)
        }
    }

    private func openCamera() {
        Task { if await AVCaptureDevice.requestAccess(for: .video) { showsCamera = true } else { showsCameraDenied = true } }
    }

    private func closeToast() {
        if case .added = toast { return dismiss() }
        analysis?.cancel()
        (toast, photo) = (nil, nil)
    }

    private func analyze(_ load: @escaping () async throws -> UIImage?) {
        analysis?.cancel()
        toast = .analyzing
        analysis = Task {
            let result: PhotoToastState
            do {
                guard let image = try await load() else { throw CocoaError(.fileReadCorruptFile) }
                try Task.checkCancellation()
                photo = image
                result = try await log(image)
            } catch {
                Self.logger.error("Could not analyze a photo: \(String(describing: error))")
                result = .failed(Self.message(for: error))
            }
            if !Task.isCancelled { toast = result }
        }
    }

    private func log(_ image: UIImage) async throws -> PhotoToastState {
        guard let client = session.backend?.client, let store = EntryStore(session: session), let jpeg = await image.foodPhotoJPEG()
        else { throw CocoaError(.featureUnsupported) }
        let response = try await NutritionAPI(client: client).resolvePhoto(base64: jpeg.base64EncodedString(), mimeType: "image/jpeg")
        // Items that come with errors are zeroed placeholders.
        guard response.errors?.isEmpty != false else { throw NutritionAPIError.invalidResponse }
        guard !response.resolved.isEmpty else { throw NutritionAPIError.notFood }
        try Task.checkCancellation()
        let mode = try SettingsStore(session: session)?.current().entryMode ?? .freeform
        try await store.addResolved(EntryBuilders.entry(
            fromPhoto: response.resolved, totals: response.totals, entryId: RecordIDs.shared.next(), date: date, mode: mode, now: .now))
        return .added(response.resolved.count)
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
