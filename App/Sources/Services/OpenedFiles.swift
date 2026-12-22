import Foundation

/// Copies of files from other apps: iOS puts what is opened with Hera into Documents/Inbox, and what is dropped on a page is copied first.
/// They can be lab reports, and Documents is in the iPhone's backup, so a copy goes as soon as it was read.
enum OpenedFiles {
    static let dropped = FileManager.default.temporaryDirectory.appending(path: "Dropped", directoryHint: .isDirectory)

    private static var folders: [URL] {
        #if os(iOS)
        [dropped, URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)]
        #else
        // A Mac opens the person's own file and makes no copy.
        [dropped]
        #endif
    }

    /// The file was read. A file that isn't one of these copies stays.
    static func done(_ url: URL) {
        let path = url.resolvingSymlinksInPath().path
        guard folders.contains(where: { path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// At launch: copies that were never read. The one that has just started Hera is only seconds old.
    static func tidy() { remove { $0 < Date(timeIntervalSinceNow: -3_600) } }

    static func removeAll() { remove { _ in true } }

    private static func remove(_ isOld: (Date) -> Bool) {
        for folder in folders {
            for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.addedToDirectoryDateKey])) ?? [] {
                let added = (try? file.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate
                if isOld(added ?? Date()) { try? FileManager.default.removeItem(at: file) }
            }
        }
    }
}
