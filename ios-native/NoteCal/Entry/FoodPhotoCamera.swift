import SwiftUI

/// The system camera. Unlike `CameraPicker`, it keeps the whole photo, so no food is cropped away.
struct FoodPhotoCamera: View {
    /// Has to close the camera too.
    let onPhoto: (UIImage) -> Void
    @State private var photos = 0

    var body: some View {
        // The system camera does not report its shutter, so this marks Use Photo.
        SystemCamera { photos += 1; onPhoto($0) }
            .sensoryFeedback(.impact(weight: .medium), trigger: photos)
    }
}

private struct SystemCamera: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let onPhoto: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        (picker.sourceType, picker.delegate) = (.camera, context.coordinator)
        return picker
    }

    func updateUIViewController(_: UIImagePickerController, context _: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: SystemCamera

        init(parent: SystemCamera) { self.parent = parent }

        func imagePickerController(_: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage else { return parent.dismiss() }
            parent.onPhoto(image)
        }

        func imagePickerControllerDidCancel(_: UIImagePickerController) { parent.dismiss() }
    }
}

/// Fades in, then out again after two seconds.
struct FoodPhotoHint: View {
    @State private var isVisible = false

    var body: some View {
        Label("Take a photo of your food", systemImage: "camera")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.black.opacity(0.5), in: .capsule)
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(false)
            .task {
                withAnimation(.easeInOut(duration: 0.4)) { isVisible = true }
                do { try await Task.sleep(for: .seconds(2.4)) } catch { return }
                withAnimation(.easeInOut(duration: 0.6)) { isVisible = false }
            }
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
        return UIGraphicsImageRenderer(size: target, format: format).jpegData(withCompressionQuality: 0.6) { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
