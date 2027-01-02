import AVFoundation
import NoteCalKit
import PhotosUI
import SwiftUI

struct FoodPhotoSheet: View {
    @Environment(\.dismiss) private var dismiss
    let date: DayKey
    @State private var ranOut = false

    var body: some View {
        if ranOut {
            PaywallView(ranOut: true) { dismiss() }
        } else {
            FoodPhotoView(date: date) { ranOut = true }
        }
    }
}

private struct FoodPhotoView: View {
    private struct ChosenPhoto: Identifiable {
        let id = UUID()
        let load: () async throws -> UIImage?
    }

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let date: DayKey
    let onRunOut: () -> Void
    @State private var photo: ChosenPhoto?
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var pickedItem: PhotosPickerItem?
    private let hasCamera = UIImagePickerController.isSourceTypeAvailable(.camera)

    var body: some View {
        Group {
            if !hasCamera { library } else if access == .authorized { camera } else { accessRequest }
        }
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            pickedItem = nil
            photo = ChosenPhoto { try await item.loadTransferable(type: Data.self).flatMap(UIImage.init) }
        }
        .accessibilityHidden(photo != nil)
        .overlay {
            if let photo {
                FoodPhotoReview(date: date, load: photo.load, onRetake: retake, onClose: close) { dismiss() }
                    .id(photo.id)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: photo?.id)
    }

    private var camera: some View {
        FoodPhotoCamera { image in photo = ChosenPhoto { image } } library: {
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

    private var header: some View { CameraCloseButton { dismiss() } }

    private func retake() {
        if session.canUseAI { photo = nil } else { onRunOut() }
    }

    /// Back to the camera, which is no use with none left.
    private func close() {
        if session.canUseAI { photo = nil } else { dismiss() }
    }

    private func askForAccess() {
        Task {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            access = AVCaptureDevice.authorizationStatus(for: .video)
        }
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
