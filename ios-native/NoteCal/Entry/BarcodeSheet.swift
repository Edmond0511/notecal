import AVFoundation
import NoteCalKit
import SwiftData
import SwiftUI
import VisionKit

struct BarcodeSheet: View {
    enum Phase: Equatable { case scanning, loading, found(SearchPick), notFound, failed(String) }

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let date: DayKey
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var phase = Phase.scanning
    @State private var lastScan = (code: "", ignoredUntil: Date.distantPast)
    @State private var isTorchOn = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Scan Barcode")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                    if canScan {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Flash", systemImage: isTorchOn ? "bolt.fill" : "bolt.slash.fill") { isTorchOn = BarcodeScanner.setTorch(!isTorchOn) }
                        }
                    }
                }
        }
        .sheet(isPresented: Binding { phase != .scanning } set: { if !$0 { closeResult() } }) {
            BarcodeResultView(phase: phase, date: date, onScanAgain: scanAgain) { dismiss() }
                .presentationDetents(phase == .loading ? [.medium] : [.large])
                .presentationDragIndicator(.visible)
        }
        .sensoryFeedback(.success, trigger: phase) { old, new in old == .scanning && new == .loading }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            access = AVCaptureDevice.authorizationStatus(for: .video)
        }
        // The camera stops behind a result, which can switch the torch off.
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.didStartRunningNotification).receive(on: DispatchQueue.main)) { _ in
            if isTorchOn { isTorchOn = BarcodeScanner.setTorch(true) }
        }
    }

    private var canScan: Bool { DataScannerViewController.isSupported && access == .authorized }

    @ViewBuilder private var content: some View {
        if !DataScannerViewController.isSupported {
            ContentUnavailableView("Scanner Unavailable", systemImage: "barcode.viewfinder", description: Text("This device cannot scan barcodes."))
        } else if access == .authorized {
            BarcodeScanner(isScanning: phase == .scanning, onScan: scanned)
                .overlay { BarcodeViewfinder() }
                .ignoresSafeArea(edges: .bottom)
        } else {
            let canAsk = access == .notDetermined
            ContentUnavailableView {
                Label("Camera Access", systemImage: "camera")
            } description: {
                Text(canAsk ? "NoteCal needs camera access to scan barcodes on food products"
                    : "Camera access is disabled. Enable it in Settings to scan barcodes.")
            } actions: {
                Button(canAsk ? "Continue" : "Open Settings") { if canAsk { askForAccess() } else { openSettings() } }.buttonStyle(.glassProminent)
            }
        }
    }

    private func askForAccess() {
        Task {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            access = AVCaptureDevice.authorizationStatus(for: .video)
        }
    }

    private func openSettings() { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }

    /// A code that stays in view is ignored for two seconds, or dragging its result down would open it again.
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
