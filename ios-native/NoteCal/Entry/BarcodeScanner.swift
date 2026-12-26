import AVFoundation
import NoteCalKit
import os
import SwiftUI
import VisionKit

/// Reports the code on every frame change, so callers ignore repeats themselves.
struct BarcodeScanner: UIViewControllerRepresentable {
    let isScanning: Bool
    let onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            isGuidanceEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onScan = onScan
        guard isScanning != scanner.isScanning else { return }
        guard isScanning else { return scanner.stopScanning() }
        do { try scanner.startScanning() } catch { Coordinator.logger.error("Could not start scanning: \(error.localizedDescription)") }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator _: Coordinator) { scanner.stopScanning() }

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: DataScannerViewControllerDelegate {
        fileprivate static let logger = Logger(subsystem: "NoteCal", category: "barcode")

        var onScan: (String) -> Void

        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func dataScanner(_: DataScannerViewController, didAdd items: [RecognizedItem], allItems _: [RecognizedItem]) { report(items) }
        func dataScanner(_: DataScannerViewController, didUpdate items: [RecognizedItem], allItems _: [RecognizedItem]) { report(items) }

        private func report(_ items: [RecognizedItem]) {
            for case .barcode(let barcode) in items {
                guard let code = barcode.payloadStringValue else { continue }
                return onScan(barcode.observation.symbology == .upce ? Barcode.upcA(fromUPCE: code) ?? code : code)
            }
        }
    }

    /// `DataScannerViewController` has no torch control of its own. The torch of any camera but its own freezes the picture.
    static func setTorch(_ isOn: Bool, on camera: AVCaptureDevice?) -> Bool {
        guard let camera, camera.hasTorch else { return false }
        do {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }
            camera.torchMode = isOn ? .on : .off
            return isOn
        } catch {
            Coordinator.logger.error("Could not switch the torch: \(error.localizedDescription)")
            return false
        }
    }
}
