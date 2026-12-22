import Foundation
import HeraBase

/// Remembers that a message came up by itself. Codes only.
public struct OverlayRecord: Codable, Equatable, Sendable {
    public var messageID: String
    public var topic: BuddyTopic
    public var day: DayKey
    public var time: ClockTime
    /// The person closed it without using it.
    public var wasDismissed: Bool

    public init(messageID: String, topic: BuddyTopic, day: DayKey, time: ClockTime, wasDismissed: Bool = false) {
        self.messageID = messageID
        self.topic = topic
        self.day = day
        self.time = time
        self.wasDismissed = wasDismissed
    }

    public init(_ message: BuddyMessage, day: DayKey, time: ClockTime) {
        self.init(messageID: message.id, topic: message.topic, day: day, time: time)
    }
}

/// What is on the screen right now.
public struct OverlaySituation: Equatable, Sendable {
    /// A sheet or field the person is filling in.
    public var isInputOpen: Bool
    public var isChatOpen: Bool
    /// First questions or the tour.
    public var isOnboarding: Bool
    public var isWorkoutRunning: Bool

    public init(isInputOpen: Bool = false, isChatOpen: Bool = false, isOnboarding: Bool = false, isWorkoutRunning: Bool = false) {
        self.isInputOpen = isInputOpen
        self.isChatOpen = isChatOpen
        self.isOnboarding = isOnboarding
        self.isWorkoutRunning = isWorkoutRunning
    }
}

public enum OverlayDecision: Equatable, Sendable {
    public enum Reason: String, Codable, CaseIterable, Sendable {
        case turnedOff, notUrgentEnough, screenIsBusy, quietHours, alreadyShown, sameTopicToday
        case enoughForToday, tooSoon, keepsBeingDismissed
    }

    case show
    case hold(Reason)
}

/// When the buddy may come up by itself. Rather too seldom than too often: a buddy that nags gets turned off.
public struct OverlayPolicy: Codable, Equatable, Sendable {
    public var isOn: Bool
    /// Morning, one thing during the day, evening (design choice).
    public var maxPerDay: Int
    public var minimumGapMinutes: Int
    public var quietFrom: ClockTime
    public var quietUntil: ClockTime
    /// After this many dismissals in a row on one day it stays quiet until tomorrow.
    public var dismissalsUntilQuiet: Int

    public init(isOn: Bool = true, maxPerDay: Int = 3, minimumGapMinutes: Int = 90,
                quietFrom: ClockTime = ClockTime(minutes: 22 * 60), quietUntil: ClockTime = ClockTime(minutes: 6 * 60),
                dismissalsUntilQuiet: Int = 2) {
        self.isOn = isOn
        self.maxPerDay = maxPerDay
        self.minimumGapMinutes = minimumGapMinutes
        self.quietFrom = quietFrom
        self.quietUntil = quietUntil
        self.dismissalsUntilQuiet = dismissalsUntilQuiet
    }

    /// Also right for a range over midnight. Equal ends mean no quiet hours.
    public func isQuiet(at time: ClockTime) -> Bool {
        let length = DayPart.minutes(from: quietFrom, to: quietUntil)
        return DayPart.minutes(from: quietFrom, to: time) < length
    }

    /// An important message skips the daily limit, the gap and the dismissals, but never quiet hours,
    /// a busy screen or "already shown".
    public func decide(_ message: BuddyMessage, history: [OverlayRecord], situation: OverlaySituation = .init(),
                       day: DayKey, time: ClockTime) -> OverlayDecision {
        guard isOn else { return .hold(.turnedOff) }
        guard message.urgency > .quiet else { return .hold(.notUrgentEnough) }
        if situation.isInputOpen || situation.isChatOpen || situation.isOnboarding || situation.isWorkoutRunning {
            return .hold(.screenIsBusy)
        }
        if isQuiet(at: time) { return .hold(.quietHours) }
        if history.contains(where: { $0.messageID == message.id }) { return .hold(.alreadyShown) }
        let today = history.filter { $0.day == day }.sorted { $0.time < $1.time }
        if today.contains(where: { $0.topic == message.topic }) { return .hold(.sameTopicToday) }
        guard message.urgency < .important else { return .show }
        if today.count >= maxPerDay { return .hold(.enoughForToday) }
        let latest = today.suffix(max(1, dismissalsUntilQuiet))
        if dismissalsUntilQuiet > 0, latest.count >= dismissalsUntilQuiet, latest.allSatisfy(\.wasDismissed) {
            return .hold(.keepsBeingDismissed)
        }
        // A record from "later today" appears after a flight west; it counts as just now.
        if let last = today.last, time.minutes - last.time.minutes < minimumGapMinutes { return .hold(.tooSoon) }
        return .show
    }

    /// The first message, most urgent first, that may come up now.
    public func next(from messages: [BuddyMessage], history: [OverlayRecord], situation: OverlaySituation = .init(),
                     day: DayKey, time: ClockTime) -> BuddyMessage? {
        BuddyUrgency.allCases.reversed().lazy
            .flatMap { urgency in messages.filter { $0.urgency == urgency } }
            .first { decide($0, history: history, situation: situation, day: day, time: time) == .show }
    }

    /// Records older than this are no longer needed ("already shown" ids carry their day).
    public static let keepDays = 14

    public static func pruned(_ history: [OverlayRecord], today: DayKey) -> [OverlayRecord] {
        history.filter { today - $0.day < keepDays }
    }
}
