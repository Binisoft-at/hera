import Foundation
import HeraBase

/// What Hera is doing right now, for the sign in the bar.
public enum HeraWork: Equatable, Sendable {
    /// The newest days from Apple Health.
    case reading
    /// Days of the past.
    case history(done: Int, total: Int)
    /// 0…1 only when every day is calculated.
    case calculating(Double?)
    /// On the Mac: the iPhone is sending.
    case receiving
    /// Looks for patterns in the journal, once the scores are done.
    case comparing
    case waitingForUnlock
    case readingFailed, calculatingFailed
    /// Earlier scores have changed.
    case news(FullRunReason)

    /// 0…1 for the ring. nil: the end isn't known.
    public var share: Double? {
        switch self {
        case .history(let done, let total): total > 0 ? min(1, max(0, Double(done) / Double(total))) : nil
        case .calculating(let share): share.map { min(1, max(0, $0)) }
        default: nil
        }
    }

    /// Stays until something else happens, so there is nothing to wait for.
    var isLasting: Bool {
        switch self {
        case .readingFailed, .calculatingFailed, .news: true
        default: false
        }
    }

    /// A new try is what helps.
    public var isProblem: Bool { self == .readingFailed || self == .calculatingFailed }

    public var title: String {
        switch self {
        case .reading: tr("I'm reading new values", "Ich lese neue Werte")
        case .history: tr("I'm reading your past", "Ich lese deine Vergangenheit")
        case .calculating(nil): tr("I'm updating your scores", "Ich rechne deine Werte neu")
        case .calculating: tr("I'm calculating every day again", "Ich rechne alle Tage neu")
        case .receiving: tr("Your iPhone is sending new numbers", "Dein iPhone schickt neue Zahlen")
        case .comparing: tr("I'm comparing your days", "Ich vergleiche deine Tage")
        case .waitingForUnlock: tr("I'm waiting until your iPhone is unlocked", "Ich warte, bis dein iPhone entsperrt ist")
        case .readingFailed: tr("I couldn't read Apple Health", "Ich konnte Apple Health nicht lesen")
        case .calculatingFailed: tr("I couldn't calculate your scores", "Ich konnte deine Werte nicht rechnen")
        case .news(let reason): reason.notice?.title ?? ""
        }
    }

    public var text: String {
        switch self {
        case .reading: tr("They come from Apple Health. It only takes a moment.", "Sie kommen aus Apple Health. Das dauert nur einen Moment.")
        case .history:
            tr("Today is ready already. Your numbers get more precise with every day I read. Keep Hera open and it goes faster.",
               "Heute ist schon fertig. Mit jedem Tag, den ich lese, werden deine Werte genauer. Lass Hera offen, dann geht es schneller.")
        case .calculating(nil): tr("Everything is up to date in a moment.", "Gleich ist alles aktuell.")
        case .calculating:
            tr("This only happens the first time and after bigger changes. Until then you see the last results.",
               "Das passiert nur beim ersten Mal und nach größeren Änderungen. Bis dahin siehst du die letzten Ergebnisse.")
        case .receiving: tr("They appear here by themselves.", "Sie erscheinen hier von selbst.")
        case .comparing:
            tr("I'm looking for patterns between your journal and your scores. The scores themselves are up to date.",
               "Ich suche Muster zwischen deinem Journal und deinen Werten. Die Werte selbst sind schon aktuell.")
        case .waitingForUnlock:
            tr("Apple Health is closed while it is locked. Then I go on by myself, and until then you see the last results.",
               "Solange es gesperrt ist, komme ich nicht an Apple Health. Danach mache ich von selbst weiter, bis dahin siehst du die letzten Ergebnisse.")
        case .readingFailed, .calculatingFailed:
            tr("You see the last results. I try again the next time you open Hera.",
               "Du siehst die letzten Ergebnisse. Beim nächsten Öffnen versuche ich es wieder.")
        case .news(let reason): reason.notice?.text ?? ""
        }
    }

    /// "1,204 / 3,410 days" or "42%", where the end is known.
    public var progressText: String? {
        switch self {
        case .history(let done, let total) where total > 0:
            HeraFormat.ratio(HeraFormat.number(Double(done)), HeraFormat.number(Double(total))) + " " + tr("days", "Tage")
        default: share.map { HeraFormat.number($0 * 100) + "%" }
        }
    }

    /// The same job never goes back: a day that is read again must not turn the ring around.
    func notBehind(_ shown: HeraWork?) -> HeraWork {
        switch (self, shown) {
        case (.history(let done, let total), .history(let before, let all)?) where total == all: .history(done: max(done, before), total: total)
        case (.calculating(let share?), .calculating(let before?)?): .calculating(max(share, before))
        default: self
        }
    }

    /// The most important thing first. What is running comes before a problem, because that is the next try. The search for patterns comes
    /// last: it repairs nothing, and it begins two seconds after a full run, when somebody may be reading the news about it. nil when she rests.
    public static func current(isLocked: Bool, past: (done: Int, total: Int)?, isCalculating: Bool, share: Double?, isReading: Bool,
                               isReceiving: Bool, isComparing: Bool, readingFailed: Bool, calculatingFailed: Bool, news: FullRunReason?) -> HeraWork? {
        if isLocked { return .waitingForUnlock }
        if let past { return .history(done: past.done, total: past.total) }
        if isCalculating { return .calculating(share) }
        if isReading { return .reading }
        if isReceiving { return .receiving }
        if readingFailed { return .readingFailed }
        if calculatingFailed { return .calculatingFailed }
        if let news, news.notice != nil { return .news(news) }
        return isComparing ? .comparing : nil
    }
}

/// Decides when the sign is there. Knows no clock of its own, so it can be tested.
public struct WorkTiming: Sendable {
    public static let appearsAfter: TimeInterval = 0.6
    public static let staysAtLeast: TimeInterval = 0.8
    /// Reading ends a moment before calculating begins. A gap this short belongs to the same job.
    public static let bridges: TimeInterval = 0.4

    public private(set) var shown: HeraWork?
    private var work: HeraWork?
    private var beganAt: TimeInterval = 0
    private var shownAt: TimeInterval = 0
    private var endedAt: TimeInterval?

    public init() {}

    /// Returns when to ask again, or nil when nothing changes by itself.
    public mutating func take(_ new: HeraWork?, at now: TimeInterval) -> TimeInterval? {
        guard let new else {
            if work != nil { (work, endedAt) = (nil, now) }
            guard shown != nil else { return nil }
            let until = max(shownAt + Self.staysAtLeast, (endedAt ?? now) + Self.bridges)
            guard now >= until else { return until }
            shown = nil
            return nil
        }
        if work == nil, endedAt.map({ now - $0 > Self.bridges }) ?? true { beganAt = now }
        (work, endedAt) = (new, nil)
        if shown == nil {
            if !new.isLasting, now < beganAt + Self.appearsAfter { return beganAt + Self.appearsAfter }
            shownAt = now
        }
        shown = new.notBehind(shown)
        return nil
    }
}
