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
    let onPhoto: (@escaping () async throws -> UIImage?) -> Void
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var pickedItem: PhotosPickerItem?
    private let hasCamera = UIImagePickerController.isSourceTypeAvailable(.camera)

    var body: some View {
        Group {
            if !hasCamera { library } else if access == .authorized { camera } else { accessRequest }
        }
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            finish { try await item.loadTransferable(type: Data.self).flatMap(UIImage.init) }
        }
    }

    private var camera: some View {
        FoodPhotoCamera { image in finish { image } } library: {
            PhotosPicker(selection: $pickedItem, matching: .images) {
                LibraryIcon()
            }
            .buttonStyle(.plain)
        }
        .overlay(alignment: .top) { header }
    }

    private var accessRequest: some View {
        VStack(spacing: 0) {
            header
            CameraAccessView(canAsk: access == .notDetermined, reason: "NoteCal needs camera access to photograph food and calculate nutrition",
                             deniedReason: "Camera access is disabled. Enable it in Settings to photograph food.", onAsk: askForAccess)
            PhotosPicker("Choose from Library", selection: $pickedItem, matching: .images).padding()
        }
        .background(Color(.systemGroupedBackground))
    }

    private var library: some View {
        VStack(spacing: 8) {
            header
            PhotosPicker("Choose from Library", selection: $pickedItem, matching: .images)
                .photosPickerStyle(.inline)
                .photosPickerDisabledCapabilities(.selectionActions)
                .ignoresSafeArea(edges: .bottom)
        }
        .background(Color(.systemGroupedBackground))
    }

    private var header: some View { CameraHeader(title: "Snap Food") { dismiss() } }

    private func askForAccess() {
        Task {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            access = AVCaptureDevice.authorizationStatus(for: .video)
        }
    }

    private func finish(_ load: @escaping () async throws -> UIImage?) {
        onPhoto(load)
        dismiss()
    }
}

private struct LibraryIcon: View {
    var body: some View {
        Label("Choose from Library", systemImage: "photo.on.rectangle")
            .labelStyle(.iconOnly)
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 56, height: 56)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
    }
}
