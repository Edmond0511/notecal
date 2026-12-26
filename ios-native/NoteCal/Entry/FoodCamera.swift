import AVFoundation
import NoteCalKit
import os
import SwiftUI

/// The back camera of Snap Food.
@MainActor @Observable final class FoodCamera {
    private static let logger = Logger(subsystem: "NoteCal", category: "camera")

    private(set) var isRunning = false
    private(set) var hasFailed = false
    private(set) var hasFlash = false
    private(set) var zoom = CameraZoom(range: 1...1, lenses: [])
    private(set) var factor = 1.0
    var isFlashOn = false

    @ObservationIgnored fileprivate let hardware = Hardware()
    @ObservationIgnored fileprivate var angle = 90.0
    @ObservationIgnored private var capture: PhotoCapture?

    func start() async {
        do {
            let device = try await hardware.start()
            (zoom, hasFlash, isRunning) = (device.zoom, device.hasFlash, true)
            setZoom(1)
        } catch {
            Self.logger.error("Could not start the camera: \(error.localizedDescription)")
            hasFailed = true
        }
    }

    func stop() {
        isRunning = false
        hardware.stop()
    }

    func setZoom(_ newFactor: Double, isSmooth: Bool = false) {
        factor = zoom.clamped(newFactor)
        hardware.setZoom(factor, isSmooth: isSmooth)
    }

    /// Where the picture is right now, which trails `factor` during a glide.
    var liveFactor: Double { hardware.zoomFactor ?? factor }

    /// Nil when the photo could not be taken.
    func takePhoto() async -> UIImage? {
        guard isRunning, capture == nil else { return nil }
        defer { capture = nil }
        do {
            let data = try await withCheckedThrowingContinuation { continuation in
                let capture = PhotoCapture(continuation)
                self.capture = capture
                hardware.takePhoto(isFlashOn: isFlashOn, angle: angle, delegate: capture)
            }
            return UIImage(data: data)
        } catch {
            Self.logger.error("Could not take a photo: \(error.localizedDescription)")
            return nil
        }
    }
}

/// Every call to the capture session runs on its own queue, because it blocks.
private final class Hardware: @unchecked Sendable {
    struct Device: Sendable {
        let zoom: CameraZoom
        let hasFlash: Bool
    }

    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "app.notecal.food-camera")
    private var device: AVCaptureDevice?

    func start() async throws -> Device {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try self.configure() }) }
        }
    }

    func stop() { queue.async { self.session.stopRunning() } }

    var zoomFactor: Double? {
        queue.sync { device.map { $0.videoZoomFactor * $0.displayVideoZoomFactorMultiplier } }
    }

    func setZoom(_ factor: Double, isSmooth: Bool) {
        queue.async {
            guard let device = self.device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            let target = min(max(factor / device.displayVideoZoomFactorMultiplier, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
            if isSmooth {
                device.ramp(toVideoZoomFactor: target, withRate: Float(CameraZoom.glideRate(from: device.videoZoomFactor, to: target)))
            } else {
                device.videoZoomFactor = target
            }
        }
    }

    func takePhoto(isFlashOn: Bool, angle: Double, delegate: PhotoCapture) {
        queue.async {
            guard let connection = self.output.connection(with: .video), connection.isActive else { return delegate.fail() }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
            let settings = AVCapturePhotoSettings()
            if isFlashOn, self.output.supportedFlashModes.contains(.on) { settings.flashMode = .on }
            self.output.capturePhoto(with: settings, delegate: delegate)
        }
    }

    private func configure() throws -> Device {
        if let device { session.startRunning(); return describe(device) }
        // The first ones join several lenses, which gives a wide view and sharp close-ups.
        let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        guard let device = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .back).devices.first else {
            throw AVError(.deviceNotConnected)
        }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw AVError(.sessionNotRunning)
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        self.device = device
        session.startRunning()
        return describe(device)
    }

    private func describe(_ device: AVCaptureDevice) -> Device {
        let scale = device.displayVideoZoomFactorMultiplier
        let range = Double(device.minAvailableVideoZoomFactor * scale)...Double(device.maxAvailableVideoZoomFactor * scale)
        return Device(zoom: CameraZoom(range: range, lenses: device.virtualDeviceSwitchOverVideoZoomFactors.map { $0.doubleValue * Double(scale) }),
                      hasFlash: device.hasFlash)
    }
}

/// AVFoundation calls this on a queue of its own, and calls `didFinishCaptureFor` last, once.
private final class PhotoCapture: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let continuation: CheckedContinuation<Data, any Error>
    private var data: Data?

    init(_ continuation: CheckedContinuation<Data, any Error>) { self.continuation = continuation }

    func fail() { continuation.resume(throwing: AVError(.sessionNotRunning)) }

    func photoOutput(_: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error _: (any Error)?) {
        data = photo.fileDataRepresentation()
    }

    func photoOutput(_: AVCapturePhotoOutput, didFinishCaptureFor _: AVCaptureResolvedPhotoSettings, error: (any Error)?) {
        if let data { continuation.resume(returning: data) } else { continuation.resume(throwing: error ?? AVError(.unknown)) }
    }
}

struct FoodCameraPreview: UIViewRepresentable {
    let camera: FoodCamera

    func makeUIView(context _: Context) -> PreviewView {
        let view = PreviewView()
        view.camera = camera
        view.layer.session = camera.hardware.session
        view.layer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context _: Context) { if camera.isRunning { view.followRotation() } }

    final class PreviewView: UIView {
        fileprivate weak var camera: FoodCamera?
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var observation: NSKeyValueObservation?

        override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        // swiftlint:disable:next force_cast
        override var layer: AVCaptureVideoPreviewLayer { super.layer as! AVCaptureVideoPreviewLayer }

        /// Keeps the picture upright on an iPad, and the photo the same way up as the picture.
        fileprivate func followRotation() {
            guard rotation == nil, let device = (layer.session?.inputs.first as? AVCaptureDeviceInput)?.device else { return }
            let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
            self.rotation = rotation
            observation = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, change in
                guard let angle = change.newValue else { return }
                MainActor.assumeIsolated { self?.rotate(to: angle) }
            }
        }

        private func rotate(to angle: Double) {
            camera?.angle = angle
            if let connection = layer.connection, connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        }
    }
}

extension UIImage {
    /// The part that a screen-filling preview of this shape shows, so nothing outside the frame is analyzed.
    nonisolated func croppedToFill(_ frame: CGSize) async -> UIImage {
        guard frame.width > 0, frame.height > 0, size.width > 0, size.height > 0 else { return self }
        let fit = min(size.width / frame.width, size.height / frame.height)
        let crop = CGSize(width: frame.width * fit, height: frame.height * fit)
        // As sharp as the 1024 by 1365 pixels that a whole photo is sent with.
        let shrink = min(1, 1600 / (max(crop.width, crop.height) * scale))
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (scale * shrink, true)
        return UIGraphicsImageRenderer(size: crop, format: format).image { _ in
            draw(at: CGPoint(x: (crop.width - size.width) / 2, y: (crop.height - size.height) / 2))
        }
    }
}
