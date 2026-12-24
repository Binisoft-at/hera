import Foundation
import HeraBase

/// A screen of the app. Every app lists its own as constants.
public struct BuddyScreen: RawRepresentable, Hashable, Codable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

/// What a message is about. The overlay shows each topic once a day.
public struct BuddyTopic: RawRepresentable, Hashable, Codable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

public enum BuddyTone: String, Codable, CaseIterable, Sendable, Identifiable {
    case calm, direct, playful

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .calm: tr("Calm", "Ruhig")
        case .direct: tr("Direct", "Direkt")
        case .playful: tr("Playful", "Verspielt")
        }
    }

    public var example: String {
        switch self {
        case .calm: tr("An easy evening would suit you.", "Ein ruhiger Abend würde dir guttun.")
        case .direct: tr("Keep the evening easy.", "Mach dir einen ruhigen Abend.")
        case .playful: tr("The sofa has a free seat tonight.", "Am Sofa ist heute Abend ein Platz frei.")
        }
    }
}

public struct BuddyPersona: Codable, Equatable, Sendable {
    public var name: String
    public var tone: BuddyTone

    public init(name: String, tone: BuddyTone = .calm) {
        self.name = name
        self.tone = tone
    }

    /// Picks the wording for the chosen tone.
    func say(calm: String, direct: String, playful: String) -> String {
        switch tone {
        case .calm: calm
        case .direct: direct
        case .playful: playful
        }
    }
}

/// Part of the person's own day, so a night worker gets the morning briefing after waking up.
public enum DayPart: String, Codable, CaseIterable, Sendable {
    case morning, midday, evening, night

    /// Morning lasts 4 hours after waking; the evening starts 4 hours before bedtime. Without own times
    /// 7:00 and 23:00 are used, an ordinary day of 16 hours awake and 8 in bed (design choice).
    public static func at(_ time: ClockTime, wake: ClockTime? = nil, bedtime: ClockTime? = nil) -> DayPart {
        let wake = wake ?? ClockTime(minutes: 7 * 60)
        let bedtime = bedtime ?? ClockTime(minutes: 23 * 60)
        let span = 4 * 60
        let sinceWake = minutes(from: wake, to: time)
        let awake = minutes(from: wake, to: bedtime)
        if sinceWake >= awake { return .night }
        // A short waking day is split in halves, so the evening isn't swallowed by the morning.
        if sinceWake < min(span, awake / 2) { return .morning }
        return awake - sinceWake <= span ? .evening : .midday
    }

    /// Minutes forward on the clock, 0…1439.
    static func minutes(from start: ClockTime, to end: ClockTime) -> Int {
        (end.minutes - start.minutes + 1_440) % 1_440
    }
}

/// Everything the buddy knows at one moment.
public struct BuddyContext: Equatable, Sendable {
    public let screen: BuddyScreen
    public let day: DayKey
    public let time: ClockTime
    /// The day and time on the clock. `day` is the day the numbers are from, and that can be an earlier one, for example on
    /// a Mac that hasn't heard from the iPhone yet.
    public let today: DayKey
    public let clock: ClockTime
    public let part: DayPart
    public let facts: [BuddyFact]
    public let isGerman: Bool
    public let persona: BuddyPersona
    /// Names of the people the person is connected with. Only for `HeraAnswers`: they are no facts, and nothing a model gets has them.
    public var people: [String] = []
    private let index: [String: Int]

    /// `wake` and `bedtime` are the person's own times; they only decide which part of the day it is.
    /// When an id appears twice, the first fact counts. Without `today` and `clock` the numbers are from right now.
    public init(screen: BuddyScreen, day: DayKey, time: ClockTime, today: DayKey? = nil, clock: ClockTime? = nil, facts: [BuddyFact],
                isGerman: Bool = HeraLanguage.isGerman, persona: BuddyPersona,
                wake: ClockTime? = nil, bedtime: ClockTime? = nil) {
        self.screen = screen
        self.day = day
        self.time = time
        self.today = today ?? day
        self.clock = clock ?? time
        self.facts = facts
        self.isGerman = isGerman
        self.persona = persona
        part = DayPart.at(time, wake: wake, bedtime: bedtime)
        index = Dictionary(facts.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func fact(_ id: String) -> BuddyFact? { index[id].map { facts[$0] } }

    /// The fact, if it really holds a value.
    public func known(_ id: String) -> BuddyFact? { fact(id).flatMap { $0.isMissing ? nil : $0 } }

    public func facts(_ ids: [String]) -> [BuddyFact] { ids.compactMap(fact) }

    /// The same moment on another screen or in another language, for example to answer a question
    /// in the language it was asked in.
    public func on(_ screen: BuddyScreen? = nil, german: Bool? = nil) -> BuddyContext {
        BuddyContext(copying: self, screen: screen ?? self.screen, isGerman: german ?? isGerman)
    }

    private init(copying other: BuddyContext, screen: BuddyScreen, isGerman: Bool) {
        self.screen = screen
        self.isGerman = isGerman
        day = other.day
        time = other.time
        today = other.today
        clock = other.clock
        part = other.part
        facts = other.facts
        persona = other.persona
        people = other.people
        index = other.index
    }

    /// Runs `body` with all texts in this context's language, whatever the app is set to.
    func speak<T>(_ body: () -> T) -> T { HeraLanguage.$forced.withValue(isGerman, operation: body) }
}
