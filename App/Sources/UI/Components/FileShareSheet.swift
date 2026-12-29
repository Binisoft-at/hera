import SwiftUI
import BinisoftKit
#if os(iOS)
import UIKit

extension View {
    /// The system's own share sheet for a file, as soon as there is one. `ShareLink` doesn't say whether something was sent; here `sent` is
    /// called only if it really went somewhere.
    func sharesFile<Item: Identifiable>(_ item: Binding<Item?>, at file: KeyPath<Item, URL>, sent: @escaping (Item) -> Void) -> some View where Item.ID == UUID {
        background(FileShareSheet(item: item, file: file, sent: sent).accessibilityHidden(true))
    }
}

private struct FileShareSheet<Item: Identifiable>: UIViewControllerRepresentable where Item.ID == UUID {
    @Binding var item: Item?
    let file: KeyPath<Item, URL>
    let sent: (Item) -> Void

    final class Coordinator { var shown: UUID? }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        return host
    }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        guard let item, context.coordinator.shown != item.id else { return }
        context.coordinator.shown = item.id
        let sheet = UIActivityViewController(activityItems: [item[keyPath: file]], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, isDone, _, _ in
            self.item = nil
            if isDone { sent(item) }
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
            AppLog.warning("The share sheet had no place to open", category: "app")
            self.item = nil
        }
    }
}
#endif
