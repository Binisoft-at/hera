import Foundation
import HeraBase

/// What one look into the shared folder found.
public struct ExchangeScan: Sendable {
    public struct Problem: Hashable, Sendable {
        public let app: String
        public let file: String
        public let reason: String
    }

    /// `source.json` files that changed since the last look.
    public var sources: [ExchangeSourceInfo] = []
    /// Day files that changed since the last look.
    public var files: [ExchangeDayFile] = []
    /// Files that couldn't be used, and why. Shown in Settings, never hidden.
    public var problems: [Problem] = []
    /// Path → modification date of every file read without a problem; the next look skips unchanged ones.
    public var seen: [String: Date] = [:]

    public init() {}
    public var isEmpty: Bool { sources.isEmpty && files.isEmpty }
}

/// Reads what the other Binisoft apps leave in the shared App Group folder. Each app only writes its own folder, and Hera
/// writes no day files at all: her numbers come from Apple Health and must not end up in another app's iCloud. What George and Nina may
/// know on this device is in a file of its own, see `SisterScoresOut`.
public enum ExchangeFolders {
    /// Real files are a few KB. Anything larger is left out.
    public static let maxFileSize = 256 * 1024

    public static func scan(root: URL, known: [String: Date] = [:], ownFolder: String = "Hera") -> ExchangeScan {
        var scan = ExchangeScan()
        for folder in list(root) where folder.lastPathComponent != ownFolder && isDirectory(folder) {
            let exchange = BinisoftExchange.exchangeFolder(appFolder: folder)
            guard isDirectory(exchange) else { continue }
            let app = folder.lastPathComponent
            read(exchange.appendingPathComponent(BinisoftExchange.sourceFileName), app: app, known: known, into: &scan) { data, scan in
                switch ExchangeReader.source(data, folder: app) {
                case .success(let info): scan.sources.append(info); return nil
                case .failure(let error): return error.explanation
                }
            }
            for url in list(BinisoftExchange.daysFolder(appFolder: folder)) where BinisoftExchange.day(fromFileName: url.lastPathComponent) != nil {
                read(url, app: app, known: known, into: &scan) { data, scan in
                    switch ExchangeReader.dayFile(data, folder: app, fileName: url.lastPathComponent) {
                    case .success(let read):
                        scan.files.append(read.file)
                        // The good facts are used; the file is read again next time so the problem stays visible.
                        return read.skipped.isEmpty ? nil : tr("\(read.skipped.count) entries couldn't be read", "\(read.skipped.count) Einträge waren nicht lesbar")
                    case .failure(let error): return error.explanation
                    }
                }
            }
        }
        return scan
    }

    /// `use` returns the reason when something was wrong.
    private static func read(_ url: URL, app: String, known: [String: Date], into scan: inout ExchangeScan,
                             use: (Data, inout ExchangeScan) -> String?) {
        guard let values = try? FileManager.default.attributesOfItem(atPath: url.path),
              let changed = values[.modificationDate] as? Date else { return }
        if known[url.path] == changed { scan.seen[url.path] = changed; return }
        func report(_ reason: String) { scan.problems.append(.init(app: app, file: url.lastPathComponent, reason: reason)) }
        guard (values[.size] as? NSNumber)?.intValue ?? 0 <= maxFileSize else {
            return report(tr("The file is too large", "Die Datei ist zu groß"))
        }
        guard let data = try? Data(contentsOf: url) else { return report(tr("The file couldn't be opened", "Die Datei ließ sich nicht öffnen")) }
        if let reason = use(data, &scan) { report(reason) } else { scan.seen[url.path] = changed }
    }

    private static func list(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && directory.boolValue
    }
}
