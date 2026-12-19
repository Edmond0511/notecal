import AVFoundation
import NoteCalKit
import PhotosUI
import SwiftUI

struct FoodPhotoSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    /// Gets a loader, because a library photo may still have to download. The sheet is closing by then.
    let onPhoto: (@escaping () async throws -> UIImage?) -> Void

    var body: some View {
        if session.subscriptions?.isPro == true {
            FoodPhotoView(onPhoto: onPhoto)
        } else {
            PaywallView { dismiss() }
        }
    }
}

private struct FoodPhotoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let onPhoto: (@escaping () async throws -> UIImage?) -> Void
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var pickedItem: PhotosPickerItem?
    private let hasCamera = UIImagePickerController.isSourceTypeAvailable(.camera)

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Snap Food")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                    if hasCamera {
                        ToolbarItem(placement: .primaryAction) {
                            PhotosPicker(selection: $pickedItem, matching: .images) { Label("Choose from Library", systemImage: "photo.on.rectangle") }
                        }
                    }
                }
        }
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            finish { try await item.loadTransferable(type: Data.self).flatMap(UIImage.init) }
        }
        .task {
            guard hasCamera, access == .notDetermined else { return }
            _ = await AVCaptureDevice.requestAccess(for: .video)
            access = AVCaptureDevice.authorizationStatus(for: .video)
        }
    }

    @ViewBuilder private var content: some View {
        if !hasCamera {
            PhotosPicker("Choose from Library", selection: $pickedItem, matching: .images)
                .photosPickerStyle(.inline)
                .photosPickerDisabledCapabilities(.selectionActions)
                .ignoresSafeArea(edges: .bottom)
        } else if access == .authorized {
            FoodPhotoCamera { image in finish { image } }.ignoresSafeArea(edges: .bottom)
        } else if access == .notDetermined {
            Color.black.ignoresSafeArea(edges: .bottom)
        } else {
            ContentUnavailableView {
                Label("Camera Access", systemImage: "camera")
            } description: {
                Text("Camera access is disabled. Enable it in Settings to photograph food.")
            } actions: {
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func finish(_ load: @escaping () async throws -> UIImage?) {
        onPhoto(load)
        dismiss()
    }
}
