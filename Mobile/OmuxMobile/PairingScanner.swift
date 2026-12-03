#if os(iOS)
import AVFoundation
import OmuxSessions
import SwiftUI
import VisionKit

struct PairingScanner: UIViewControllerRepresentable {
    let complete: (Result<String, any Error>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(complete: complete)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        guard DataScannerViewController.isSupported else {
            let coordinator = context.coordinator
            Task { coordinator.finish(.failure(ScanError.unavailable)) }
            return UIViewController()
        }

        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            recognizesMultipleItems: false, isHighlightingEnabled: true
        )
        let coordinator = context.coordinator
        scanner.delegate = coordinator
        coordinator.start(scanner)
        return scanner
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: UIViewController, coordinator: Coordinator) {
        coordinator.cancel()
        (controller as? DataScannerViewController)?.stopScanning()
    }

    enum ScanError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            "The camera is unavailable. Copy the pairing link on your Mac and paste it here."
        }
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let complete: (Result<String, any Error>) -> Void
        private var finished = false
        private var startTask: Task<Void, Never>?

        init(complete: @escaping (Result<String, any Error>) -> Void) {
            self.complete = complete
        }

        func start(_ scanner: DataScannerViewController) {
            startTask = Task { [weak self, weak scanner] in
                let allowed = await AVCaptureDevice.requestAccess(for: .video)
                guard !Task.isCancelled, let self, let scanner else { return }
                guard allowed, DataScannerViewController.isAvailable else {
                    self.finish(.failure(ScanError.unavailable))
                    return
                }
                do { try scanner.startScanning() }
                catch { self.finish(.failure(ScanError.unavailable)) }
            }
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                guard case let .barcode(barcode) = item, let link = barcode.payloadStringValue,
                      (try? SessionPairing(link: link)) != nil else { continue }
                dataScanner.stopScanning()
                finish(.success(link))
                return
            }
        }

        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            finish(.failure(ScanError.unavailable))
        }

        func cancel() {
            finished = true
            startTask?.cancel()
        }

        func finish(_ result: Result<String, any Error>) {
            guard !finished else { return }
            cancel()
            complete(result)
        }
    }
}
#endif
