import NoteCalKit
import SwiftUI

struct FoodPhotoCamera<Library: View>: View {
    let onPhoto: (UIImage) -> Void
    @ViewBuilder let library: Library
    @State private var camera = FoodCamera()
    @State private var frame = CGSize.zero
    @State private var isTaking = false
    @State private var showsHint = true
    @GestureState private var pinchStart: Double?
    @State private var errorMessage: String?
    @State private var shots = 0

    var body: some View {
        VStack {
            Spacer(minLength: 16)
            controls
        }
        .frame(maxWidth: .infinity)
        .background { picture.ignoresSafeArea() }
        .task { await camera.start() }
        .task {
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            withAnimation(.easeInOut(duration: 0.6)) { showsHint = false }
        }
        .onDisappear { camera.stop() }
        .searchErrorAlert($errorMessage)
        .sensoryFeedback(.impact(weight: .medium), trigger: shots)
        .sensoryFeedback(.selection, trigger: camera.zoom.step(for: camera.factor))
    }

    private var picture: some View {
        Color.black
            .overlay { if !camera.hasFailed { FoodCameraPreview(camera: camera).accessibilityHidden(true) } }
            .clipped()
            .contentShape(.rect)
            .gesture(pinch)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { frame = $0 }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .updating($pinchStart) { value, start, _ in
                let from = start ?? (camera.isRunning ? camera.liveFactor : camera.factor)
                start = from
                camera.setZoom(from * value.magnification)
            }
    }

    private var controls: some View {
        VStack(spacing: 24) {
            if camera.hasFailed {
                CameraHint(title: "Camera unavailable. Choose a photo instead", symbol: "exclamationmark.circle")
            } else {
                CameraHint(title: "Take a photo of your food", symbol: "camera").opacity(showsHint ? 1 : 0).accessibilityHidden(!showsHint)
                if camera.zoom.steps.count > 1 { FoodZoomBar(camera: camera) }
            }
            HStack {
                library
                Spacer()
                shutter
                Spacer()
                GlassIconButton(camera.isFlashOn ? "Turn Flash Off" : "Turn Flash On", camera.isFlashOn ? "bolt.fill" : "bolt.slash", size: 56, tint: nil) {
                    camera.isFlashOn.toggle()
                }
                .opacity(camera.hasFlash ? 1 : 0)
                .disabled(!camera.hasFlash)
            }
            .frame(maxWidth: 320)
        }
        .padding(.horizontal)
        .padding(.bottom, 24)
    }

    private var shutter: some View {
        Button(action: takePhoto) {
            Circle().fill(.white).frame(width: 62, height: 62).padding(8).glassEffect(.clear.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(!camera.isRunning || isTaking)
        .accessibilityLabel("Take Photo")
    }

    private func takePhoto() {
        shots += 1
        isTaking = true
        Task {
            if let photo = await camera.takePhoto()?.croppedToFill(frame) { onPhoto(photo) } else {
                errorMessage = "Could not take the photo. Please try again."
            }
            isTaking = false
        }
    }
}

/// The lenses as buttons. The chosen one shows the exact zoom while pinching.
private struct FoodZoomBar: View {
    let camera: FoodCamera

    var body: some View {
        let selected = camera.zoom.step(for: camera.factor)
        HStack(spacing: 0) {
            ForEach(camera.zoom.steps, id: \.self) { step in
                let isSelected = step == selected
                Button { camera.setZoom(step, isSmooth: true) } label: {
                    Text(isSelected ? CameraZoom.text(camera.factor) : CameraZoom.text(step).replacing("×", with: ""))
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.white : .primary)
                        .frame(width: 44, height: 36)
                        .background(isSelected ? Color.accentColor : .clear, in: .capsule)
                        .padding(.vertical, 4)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Zoom \(CameraZoom.text(step))")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(.easeInOut(duration: CameraZoom.glideDuration), value: selected)
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .glassEffect(.regular, in: .capsule)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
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
