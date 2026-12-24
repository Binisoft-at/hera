import Foundation
import BinisoftKitCore
import HeraCore
#if os(iOS) || os(watchOS)
import WidgetKit
#endif

/// The snapshot for widgets and complications in the shared folder of this device: `<group>/Hera/snapshot.json`.
/// Each device has its own; the watch gets its copy from the iPhone. Other Binisoft apps can read the folder, so only `forWidgets` goes in.
enum WidgetBridge {
    static var folder: URL? {
        guard let group = AppIdentifiers.main.sharedAppGroup,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent(AppInfo.name, isDirectory: true)
    }

    private static var file: SnapshotFile<HeraSnapshot>? {
        folder.map { SnapshotFile<HeraSnapshot>(folder: $0, name: HeraSnapshot.fileName) }
    }

    /// Hera's own folder, there from her first start on. Serena may take it as the sign that Hera is on this device.
    static func makeFolder() {
        guard let folder, !FileManager.default.fileExists(atPath: folder.path) else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            protect(folder)
        } catch {
            AppLog.warning("Hera's folder couldn't be made: \(error.localizedDescription)", category: "apps")
        }
    }

    /// Writes the snapshot and reloads the widgets when a face would change. Returns what was there before.
    @discardableResult
    static func publish(_ snapshot: HeraSnapshot) -> HeraSnapshot? {
        guard let file else { return nil }
        let snapshot = snapshot.forWidgets, before = file.read()
        do {
            try file.write(snapshot)
            protect(file.url)
        } catch {
            AppLog.warning("Widget snapshot not written: \(error.localizedDescription)", category: "widgets")
            return before
        }
        guard !snapshot.looksLike(before) else { return before }
        #if os(iOS) || os(watchOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        return before
    }

    /// Today's night as the watch calculated it, while the widgets still show that one.
    static var nightFromWatch: HeraSnapshot? {
        guard let known = file?.read(), known.isFromWatch == true, known.day == DayKey(Date()) else { return nil }
        return known
    }

    /// The snapshot to show. It brings the language chosen on the iPhone, because widgets and the watch have no setting
    /// of their own. The country is the one of this device.
    static func read() -> HeraSnapshot? {
        // Only once: several widgets read at the same time.
        if HeraRegion.current == nil { HeraRegion.follow() }
        let snapshot = file?.read()
        HeraLanguage.apply(snapshot.map { $0.isGerman ? .german : .english } ?? .standard)
        return snapshot
    }

    static func erase() {
        eraseDays()
        guard let file else { return }
        try? FileManager.default.removeItem(at: file.url)
        #if os(iOS) || os(watchOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    /// Out of device backups, readable after the first unlock (a complication has to work on a locked phone).
    static func protect(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        #if !os(macOS)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        #endif
    }
}
