import SwiftUI

/// The system camera. Unlike `CameraPicker`, it keeps the whole photo, so no food is cropped away.
struct FoodPhotoCamera: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    /// Has to close the camera too.
    let onPhoto: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        (picker.sourceType, picker.delegate) = (.camera, context.coordinator)
        return picker
    }

    func updateUIViewController(_: UIImagePickerController, context _: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: FoodPhotoCamera

        init(parent: FoodPhotoCamera) { self.parent = parent }

        func imagePickerController(_: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onPhoto(image) } else { parent.dismiss() }
        }

        func imagePickerControllerDidCancel(_: UIImagePickerController) { parent.dismiss() }
    }
}

extension UIImage {
    /// At most 1024 pixels wide, to stay well under the server's upload limit. Redrawing also drops the location.
    nonisolated func foodPhotoJPEG() async -> Data? {
        let pixelWidth = size.width * scale
        guard pixelWidth > 0 else { return nil }
        let width = min(pixelWidth, 1024)
        let target = CGSize(width: width, height: (size.height * width / size.width).rounded())
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        return UIGraphicsImageRenderer(size: target, format: format).jpegData(withCompressionQuality: 0.5) { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
