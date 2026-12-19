import NoteCalKit
import os
import SwiftUI

enum WeightPhoto: Identifiable, Equatable {
    case stored(String), new(UUID, Data)

    private static let maxSide: CGFloat = 1024

    var id: String { switch self { case .stored(let reference): reference; case .new(let id, _): id.uuidString } }
    var reference: String? { if case .stored(let reference) = self { reference } else { nil } }
    var newJPEG: Data? { if case .new(_, let jpeg) = self { jpeg } else { nil } }

    /// Crops to the center square. Redrawing also drops the photo's location and other metadata.
    nonisolated static func squareJPEG(_ image: UIImage) async -> Data? {
        let short = min(image.size.width, image.size.height)
        guard short > 0 else { return nil }
        let side = min(short * image.scale, maxSide), scale = side / short
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).jpegData(withCompressionQuality: 0.7) { _ in
            image.draw(in: CGRect(origin: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), size: size))
        }
    }
}

struct WeightPhotoImage: View {
    private static let logger = Logger(subsystem: "NoteCal", category: "photos")

    @Environment(AppSession.self) private var session
    let photo: WeightPhoto
    var contentMode = ContentMode.fill
    @State private var image: UIImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else if isMissing {
                Image(systemName: "photo").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary.opacity(contentMode == .fill ? 1 : 0))
        .task(id: photo.id) { await load() }
    }

    private func load() async {
        isMissing = false
        do {
            switch photo {
            case .new(_, let jpeg): image = UIImage(data: jpeg)
            case .stored(let reference): image = try await session.services?.photos.resolve(reference).flatMap { UIImage(contentsOfFile: $0.path) }
            }
        } catch {
            Self.logger.warning("Photo load failed: \(error.localizedDescription)")
        }
        isMissing = image == nil
    }
}

struct WeightPhotoPreview: View {
    @Environment(\.dismiss) private var dismiss
    let photo: WeightPhoto

    var body: some View {
        WeightPhotoImage(photo: photo, contentMode: .fit)
            .background(.black)
            .contentShape(.rect)
            .onTapGesture { dismiss() }
            .overlay(alignment: .topTrailing) {
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding()
            }
            .environment(\.colorScheme, .dark)
    }
}

/// The system camera with its square crop step.
struct CameraPicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let onPhoto: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        (picker.sourceType, picker.allowsEditing, picker.delegate) = (.camera, true, context.coordinator)
        return picker
    }

    func updateUIViewController(_: UIImagePickerController, context _: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.onPhoto((info[.editedImage] ?? info[.originalImage]) as? UIImage)
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_: UIImagePickerController) { parent.dismiss() }
    }
}
