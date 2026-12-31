import AVFoundation
import SwiftUI
import Vision
import VisionKit

/// Un code lu par la caméra ou sur une image.
struct ReadCode: Equatable {
    let text: String
    let kind: CardCodeKind
}

enum CodeReading {
    static let symbologies: [VNBarcodeSymbology] = [.ean13, .ean8, .code128, .code39, .codabar, .itf14, .i2of5, .qr, .aztec, .pdf417]

    static func kind(_ symbology: VNBarcodeSymbology) -> CardCodeKind? {
        switch symbology {
        case .ean13: return .ean13
        case .ean8: return .ean8
        case .code128: return .code128
        case .code39: return .code39
        case .codabar: return .codabar
        case .itf14, .i2of5: return .itf
        case .qr: return .qr
        case .aztec: return .aztec
        case .pdf417: return .pdf417
        default: return nil
        }
    }

    static func read(_ observation: VNBarcodeObservation) -> ReadCode? {
        guard let text = observation.payloadStringValue, !text.isEmpty, let kind = kind(observation.symbology) else { return nil }
        return ReadCode(text: text, kind: kind)
    }

    /// Une capture de l'appli du magasin, ou une photo de la carte. Tout se lit sur le téléphone.
    static func find(in images: [UIImage]) async -> ReadCode? {
        return await Task.detached(priority: .userInitiated) { () -> ReadCode? in
            for image in images {
                guard let picture = image.cgImage else { continue }
                let request: VNDetectBarcodesRequest = VNDetectBarcodesRequest()
                request.symbologies = CodeReading.symbologies
                try? VNImageRequestHandler(cgImage: picture, options: [:]).perform([request])
                if let code = (request.results ?? []).compactMap({ CodeReading.read($0) }).first { return code }
            }
            return nil
        }.value
    }
}

/// La caméra, qui s'arrête au premier code lu.
struct CodeScanner: UIViewControllerRepresentable {
    let onRead: (ReadCode) -> Void

    @MainActor static var isSupported: Bool { return DataScannerViewController.isSupported }

    /// La demande d'iOS la première fois, puis la réponse déjà donnée.
    @MainActor static func isAllowed() async -> Bool {
        guard await AVCaptureDevice.requestAccess(for: .video) else { return false }
        return DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller: DataScannerViewController = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: CodeReading.symbologies)], qualityLevel: .accurate, recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false, isPinchToZoomEnabled: true, isGuidanceEnabled: false, isHighlightingEnabled: true)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        if !controller.isScanning && !context.coordinator.isDone { try? controller.startScanning() }
    }

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { return Coordinator(onRead: onRead) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onRead: (ReadCode) -> Void
        private(set) var isDone: Bool = false

        init(onRead: @escaping (ReadCode) -> Void) { self.onRead = onRead }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            if isDone { return }
            for item in addedItems {
                guard case .barcode(let barcode) = item, let code = CodeReading.read(barcode.observation) else { continue }
                isDone = true
                dataScanner.stopScanning()
                onRead(code)
                return
            }
        }
    }
}
