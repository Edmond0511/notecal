import AVFoundation
import NoteCalKit
import SwiftData
import SwiftUI
import VisionKit

struct BarcodeSheet: View {
    enum Phase: Equatable { case scanning, loading, found(SearchPick), notFound, failed(String) }

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let date: DayKey
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var phase = Phase.scanning
    @State private var lastScan = (code: "", ignoredUntil: Date.distantPast)
    @State private var isTorchOn = false
    @State private var camera: AVCaptureDevice?

    var body: some View {
        screen
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: phase)
            .sensoryFeedback(.success, trigger: phase) { old, new in old == .scanning && new == .loading }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                access = AVCaptureDevice.authorizationStatus(for: .video)
            }
            // The camera stops behind a result, which can switch the torch off.
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.didStartRunningNotification).receive(on: DispatchQueue.main)) { notification in
                let inputs = (notification.object as? AVCaptureSession)?.inputs ?? []
                camera = inputs.lazy.compactMap { ($0 as? AVCaptureDeviceInput)?.device }.first(where: \.hasTorch)
                if isTorchOn { isTorchOn = BarcodeScanner.setTorch(true, on: camera) }
            }
    }

    private var screen: some View {
        VStack(spacing: 0) {
            CameraHeader(title: "Scan Barcode") { dismiss() }
            if canScan { controls } else { unavailable }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if canScan {
                BarcodeScanner(isScanning: phase == .scanning, onScan: scanned)
                    .overlay { BarcodeViewfinder(isScanning: phase == .scanning) }
                    .ignoresSafeArea()
            } else {
                Color(.systemGroupedBackground).ignoresSafeArea()
            }
        }
    }

    private var canScan: Bool { DataScannerViewController.isSupported && access == .authorized }

    @ViewBuilder private var controls: some View {
        Spacer(minLength: 16)
        if phase == .scanning {
            VStack(spacing: 24) {
                CameraHint(title: "Line up the barcode", symbol: "barcode")
                GlassIconButton(isTorchOn ? "Turn Flash Off" : "Turn Flash On", isTorchOn ? "bolt.fill" : "bolt.slash", size: 56, tint: nil) {
                    isTorchOn = BarcodeScanner.setTorch(!isTorchOn, on: camera)
                }
            }
            .padding(.bottom, 24)
            .transition(.opacity)
        } else {
            BarcodeResultPanel(phase: phase, date: date, onScanAgain: scanAgain, onClose: closeResult) { dismiss() }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: 560)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder private var unavailable: some View {
        if DataScannerViewController.isSupported {
            CameraAccessView(canAsk: access == .notDetermined, reason: "NoteCal needs camera access to scan barcodes on food products",
                             deniedReason: "Camera access is disabled. Enable it in Settings to scan barcodes.", onAsk: askForAccess)
        } else {
            ContentUnavailableView("Scanner Unavailable", systemImage: "barcode.viewfinder", description: Text("This device cannot scan barcodes."))
        }
    }

    private func askForAccess() {
        Task {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            access = AVCaptureDevice.authorizationStatus(for: .video)
        }
    }

    /// A code that stays in view is ignored for two seconds, or closing its result would open it again.
    private func closeResult() {
        guard phase != .scanning else { return }
        lastScan.ignoredUntil = .now + 2
        phase = .scanning
    }

    private func scanAgain() {
        lastScan.ignoredUntil = .distantPast
        phase = .scanning
    }

    private func scanned(_ code: String) {
        guard phase == .scanning, code != lastScan.code || .now > lastScan.ignoredUntil else { return }
        (lastScan.code, phase) = (code, .loading)
        Task {
            let result = await lookUp(code)
            // The user may have gone back to scanning, or on to another product.
            if phase == .loading, lastScan.code == code { phase = result }
        }
    }

    private func lookUp(_ code: String) async -> Phase {
        guard let client = session.backend?.client else { return .failed("Something went wrong") }
        do { return .found(SearchPick(try await BarcodeAPI(client: client).lookup(barcode: code))) } catch let error as BarcodeAPIError {
            return switch error {
            case .notFound: .notFound
            case .network: .failed("Network error. Check your connection")
            case .tooManyRequests: .failed("Too many requests. Try again in a moment")
            case .lookupFailed: .failed("Couldn't look up this barcode")
            }
        } catch { return .failed("Something went wrong") }
    }
}
