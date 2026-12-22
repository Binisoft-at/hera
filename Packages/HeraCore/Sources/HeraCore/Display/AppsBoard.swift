import BinisoftKitCore
import Foundation
import HeraBase

/// How the exchange with the other Binisoft apps is going, one line per app.
public struct AppsBoard: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        /// Wrote something in the last days.
        case active
        /// Wrote before, but not lately.
        case quiet
        case neverSeen

        public var title: String {
            switch self {
            case .active: tr("Connected", "Verbunden")
            case .quiet: tr("Quiet", "Länger still")
            case .neverSeen: tr("Not connected", "Nicht verbunden")
            }
        }

        public var symbol: String {
            switch self {
            case .active: "checkmark"
            case .quiet: "pause"
            case .neverSeen: "circle.dashed"
            }
        }
    }

    public struct Row: Equatable, Identifiable, Sendable {
        public var app: SiblingApp
        public var status: Status
        public var lastWrote: Date?
        public var problems: [ExchangeScan.Problem]
        /// Serena only: when the sleep numbers Hera has from her were written.
        public var sleepWrote: Date?
        public var id: SiblingApp { app }
    }

    public var rows: [Row]
    /// Files of folders Hera doesn't know.
    public var otherProblems: [ExchangeScan.Problem]

    /// An app that wrote within this many days counts as connected.
    static let activeDays = 7.0

    /// - Parameter serena: the last look at Serena's sleep numbers. They don't come with the day files.
    public init(sources: [String: Date], problems: [ExchangeScan.Problem], serena: SerenaLook? = nil, now: Date = Date()) {
        let problems = problems + [serena?.problem].compactMap { $0 }
        rows = SiblingApp.allCases.map { app in
            let sleep = app == .serena ? serena?.writtenAt : nil, last = [sources[app.rawValue], sleep].compactMap { $0 }.max()
            // Thalia's list of goals only changes when the goals do.
            let isRecent = last.map { app == .thalia || now.timeIntervalSince($0) < Self.activeDays * 86_400 } ?? false
            return Row(app: app, status: last == nil ? .neverSeen : isRecent ? .active : .quiet, lastWrote: last,
                       problems: problems.filter { $0.app.lowercased() == app.rawValue }, sleepWrote: sleep)
        }
        otherProblems = problems.filter { SiblingApp(rawValue: $0.app.lowercased()) == nil }
    }

    public var connectedCount: Int { rows.count { $0.status != .neverSeen } }
    public var problemCount: Int { rows.reduce(otherProblems.count) { $0 + $1.problems.count } }

    /// Text for a support message: which app wrote when, and what couldn't be read. No values from the files.
    public func report(version: String, lastScan: Date?, hasFolder: Bool) -> String {
        func stamp(_ date: Date?) -> String { date.map { ISO8601DateFormatter().string(from: $0) } ?? "never" }
        var lines = ["Hera \(version)", "Last look: \(stamp(lastScan))", "Shared folder: \(hasFolder ? "available" : "not available")", ""]
        lines += rows.map { row in "\(row.app.name): \(row.status == .neverSeen ? "never seen" : "last wrote \(stamp(row.lastWrote))")" }
        let problems = rows.flatMap(\.problems) + otherProblems
        lines += ["", problems.isEmpty ? "No problems" : "Problems: \(problems.count)"]
        lines += problems.map { "\($0.app)/\($0.file): \($0.reason)" }
        return lines.joined(separator: "\n")
    }
}

public extension ExchangeScan.Problem {
    /// "Tuesday's file" in plain words: the day, or the app's own card.
    var place: String {
        let name = file.split(separator: ".").first.map(String.init) ?? file
        if let day = DayKey(name) { return HeraFormat.day(day, withYear: true) }
        if file == SerenaFile.name { return tr("Your nights", "Deine Nächte") }
        return file == BinisoftExchange.sourceFileName ? tr("The app's own description", "Beschreibung der App") : file
    }
}

public extension SiblingApp {
    /// Address that opens the app. George and Serena have none.
    var url: URL? {
        switch self {
        case .george, .serena: nil
        case .nina, .maria, .theo, .finn, .thalia: URL(string: rawValue + "://")
        }
    }

    /// Numbers in Hera that come from this app or get better with it.
    var metrics: [MetricID] {
        switch self {
        case .george: [.hardSets, .liftedVolume, .muscularLoad]
        case .nina: [.calories, .protein, .water]
        case .serena: [.sleepScore, .timeAsleep, .sleepNeed, .sleepBank]
        case .maria: [.mindfulMinutes]
        case .theo: [.tasksDone, .focusUnits]
        case .finn: [.spending]
        case .thalia: []
        }
    }
}
