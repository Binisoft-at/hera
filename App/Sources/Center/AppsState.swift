import Foundation
import BinisoftKit
import HeraCore

/// What Hera knows about the other Binisoft apps on this device.
struct AppsState: Equatable {
    /// App id → when it last wrote something.
    private(set) var sources: [String: Date] = [:]
    /// Files already read, with their dates.
    private(set) var seen: [String: Date] = [:]
    private(set) var problems: [ExchangeScan.Problem] = []
    private(set) var lastScan: Date?
    /// Serena's sleep numbers come in a file of their own. nil until Hera has looked.
    private(set) var serena: SerenaLook?

    static var folder: URL? {
        AppIdentifiers.main.sharedAppGroup.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }

    private static let sourcesKey = "hera.apps.sources", seenKey = "hera.apps.seen"

    mutating func load() {
        let defaults = UserDefaults.standard
        sources = defaults.dictionary(forKey: Self.sourcesKey) as? [String: Date] ?? [:]
        seen = defaults.dictionary(forKey: Self.seenKey) as? [String: Date] ?? [:]
    }

    mutating func take(_ scan: ExchangeScan) {
        for info in scan.sources { sources[info.source.lowercased()] = info.generatedDate ?? Date() }
        for file in scan.files {
            let source = file.source.lowercased()
            guard let date = file.generatedDate else { continue }
            sources[source] = max(sources[source] ?? date, date)
        }
        seen = scan.seen
        problems = scan.problems
        lastScan = Date()
        UserDefaults.standard.set(sources, forKey: Self.sourcesKey)
        UserDefaults.standard.set(seen, forKey: Self.seenKey)
        for problem in scan.problems { AppLog.warning("\(problem.app): \(problem.file) – \(problem.reason)", category: "apps") }
    }

    mutating func take(_ look: SerenaLook) {
        if let problem = look.problem, problem != serena?.problem { AppLog.warning("\(problem.app): \(problem.file) – \(problem.reason)", category: "apps") }
        serena = look
    }

    mutating func forgetSerena() { serena = nil }

    /// After its files were deleted from the archive. Otherwise they would count as read and never come back.
    mutating func reset() {
        self = AppsState()
        for key in [Self.sourcesKey, Self.seenKey] { UserDefaults.standard.removeObject(forKey: key) }
    }

    func isConnected(_ app: SiblingApp) -> Bool { sources[app.rawValue] != nil || (app == .serena && serena?.writtenAt != nil) }
}
