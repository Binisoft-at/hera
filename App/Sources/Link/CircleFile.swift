import Foundation
import SwiftUI
import BinisoftKit
import HeraCore
#if os(iOS)
import UIKit
#endif

/// An invitation, an answer or somebody's numbers as a file. Always called the same: the name of a file can be read by everybody on the way.
enum CircleFile {
    private static var folder: URL { FileManager.default.temporaryDirectory.appending(path: "Circle", directoryHint: .isDirectory) }

    static func write(_ letter: CircleLetter) throws -> URL {
        // A folder of its own, because the share sheet may still be reading the file before.
        let place = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let url = place.appending(path: "Hera.\(CircleLetter.fileExtension)", directoryHint: .notDirectory)
        #if os(iOS)
        try letter.bytes.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try letter.bytes.write(to: url, options: .atomic)
        #endif
        return url
    }

    /// Not more than a letter can have, whatever the file claims to be.
    static func read(_ url: URL) throws -> Data {
        let isBorrowed = url.startAccessingSecurityScopedResource()
        defer { if isBorrowed { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: CircleLetter.largestFile + 1) ?? Data()
        guard data.count <= CircleLetter.largestFile else { throw CircleError.tooLarge }
        return data
    }

    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}

extension View {
    /// Shows the share sheet for a file as soon as there is one. `sent` is called only if it really went somewhere.
    func sharesCircleFile(_ outgoing: Binding<CircleCenter.Outgoing?>, sent: @escaping (CircleCenter.Outgoing) -> Void) -> some View {
        #if os(iOS)
        background(CircleShareSheet(outgoing: outgoing, sent: sent).accessibilityHidden(true))
        #else
        // The Mac reads and never sends.
        self
        #endif
    }
}

#if os(iOS)
/// The system's own share sheet. `ShareLink` doesn't say whether something was sent, and "last sent" has to be true.
private struct CircleShareSheet: UIViewControllerRepresentable {
    @Binding var outgoing: CircleCenter.Outgoing?
    let sent: (CircleCenter.Outgoing) -> Void

    final class Coordinator { var shown: UUID? }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        return host
    }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        guard let outgoing, context.coordinator.shown != outgoing.id else { return }
        context.coordinator.shown = outgoing.id
        let sheet = UIActivityViewController(activityItems: [outgoing.file], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, isDone, _, _ in
            self.outgoing = nil
            if isDone { sent(outgoing) }
        }
        // On the iPad it is a bubble and needs something to point at.
        sheet.popoverPresentationController?.sourceView = host.view
        Task { @MainActor in
            // A question that is still closing would swallow it.
            for _ in 0..<30 {
                if host.viewIfLoaded?.window != nil, host.presentedViewController == nil {
                    sheet.popoverPresentationController?.sourceRect = host.view.bounds
                    host.present(sheet, animated: true)
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            AppLog.warning("The share sheet had no place to open", category: "circle")
            self.outgoing = nil
        }
    }
}
#endif
