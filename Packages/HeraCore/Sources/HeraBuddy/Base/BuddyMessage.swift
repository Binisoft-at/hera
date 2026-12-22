import Foundation
import HeraBase

/// What a message offers to do. The app decides how; the buddy never does it by itself.
public enum BuddyAction: Codable, Hashable, Sendable {
    case openScreen(BuddyScreen)
    case openMetric(MetricID)
    /// Opens the entry sheet for one item, for example a journal factor.
    case log(String)
    /// Starts a planned session (its id).
    case startSession(String)
    case setBedtimeReminder(ClockTime)
    /// Puts a question into the chat.
    case ask(String)

    public var title: String {
        switch self {
        case .openScreen(.home): tr("See your day", "Deinen Tag ansehen")
        case .openScreen(let screen): tr("See \(screen.heraTitle)", "\(screen.heraTitle) ansehen")
        case .openMetric(let metric): tr("See \(metric.title)", "\(metric.title) ansehen")
        case .log: tr("Log it", "Eintragen")
        case .startSession: tr("Start", "Starten")
        case .setBedtimeReminder(let time): tr("Remind me at \(time.text)", "Um \(time.text) erinnern")
        case .ask: tr("Ask", "Fragen")
        }
    }
}

public enum BuddyUrgency: Int, Codable, Comparable, CaseIterable, Sendable {
    /// Stays on its card; never comes up by itself.
    case quiet
    case normal
    /// Worth interrupting for, but never at night.
    case important

    public static func < (a: BuddyUrgency, b: BuddyUrgency) -> Bool { a.rawValue < b.rawValue }
}

/// How a line is meant. Praise and concern need a fact, and praise is only for something the person did, never for a value; the tests enforce it.
public enum BuddyFeeling: String, Codable, CaseIterable, Sendable {
    case neutral, praise, concern, missing
}

/// One sentence or two about one thing.
public struct BuddyLine: Equatable, Sendable {
    public var symbol: String
    public var text: String
    /// Ids of the facts behind it.
    public var why: [String]
    public var feeling: BuddyFeeling
    public var action: BuddyAction?

    public init(symbol: String, text: String, why: [String], feeling: BuddyFeeling = .neutral, action: BuddyAction? = nil) {
        self.symbol = symbol
        self.text = text
        self.why = why
        self.feeling = feeling
        self.action = action
    }
}

/// A finished text. Not stored: the app keeps only `id` and `topic`, and the text is written again when needed.
public struct BuddyMessage: Equatable, Identifiable, Sendable {
    /// Same day, same topic, same content state = same id, so the app can show it only once.
    public var id: String
    public var topic: BuddyTopic
    public var symbol: String
    public var title: String
    public var lines: [BuddyLine]
    public var action: BuddyAction?
    public var urgency: BuddyUrgency

    public init(id: String, topic: BuddyTopic, symbol: String, title: String, lines: [BuddyLine],
                action: BuddyAction? = nil, urgency: BuddyUrgency = .normal) {
        self.id = id
        self.topic = topic
        self.symbol = symbol
        self.title = title
        self.lines = lines
        self.action = action
        self.urgency = urgency
    }

    public var body: String { lines.map(\.text).joined(separator: " ") }
    /// One line below the other, for the chat: several reasons in one block are hard to read.
    public var paragraphs: String { lines.map(\.text).joined(separator: "\n") }

    /// Ids of all facts behind the message, without repeats.
    public var why: [String] {
        var seen = Set<String>()
        return lines.flatMap(\.why).filter { seen.insert($0).inserted }
    }

    /// The strongest feeling in it; concern wins over praise.
    public var feeling: BuddyFeeling {
        let all = Set(lines.map(\.feeling))
        return [.concern, .praise, .missing].first(where: all.contains) ?? .neutral
    }
}
