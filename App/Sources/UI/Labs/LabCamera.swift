#if os(iOS)
import SwiftUI
import VisionKit

/// Apple's document camera: it finds the page, straightens it and takes several pages in a row.
struct LabCamera: UIViewControllerRepresentable {
    /// Gets the photos, or an empty list after "Cancel". They were never written to the photo library.
    let finish: ([Data]) -> Void

    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let finish: ([Data]) -> Void

        init(finish: @escaping ([Data]) -> Void) { self.finish = finish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let pages = (0..<min(scan.pageCount, LabReader.maxPages)).compactMap { index in
                autoreleasepool { scan.imageOfPage(at: index).jpegData(compressionQuality: 0.9) }
            }
            finish(pages)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { finish([]) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { finish([]) }
    }
}
#endif
