import Foundation
import HeraBase
internal import SerenaCore

/// One night as Serena counts it. She knows more than Hera (her diary, her goal, her week, corrections), so for what is in here her
/// numbers are the ones both apps show.
public struct SerenaNight: Codable, Equatable, Sendable {
    /// The day of waking up.
    public var day: DayKey
    public var score: Int
    /// 0…100 by `SleepDriver.rawValue`. A part Serena couldn't judge isn't in here.
    public var parts: [String: Int]
    public var asleepMinutes: Int
    /// What the night was judged against, and the part of it without training, debt and naps.
    public var needMinutes: Int
    public var baseNeedMinutes: Int
    /// After the night. nil when Serena doesn't know it.
    public var debtMinutes: Int?
    public var bankMinutes: Int?
    public var fellAsleep: Date
    public var wokeUp: Date
    /// Only from her sleep diary, without a recording.
    public var isDiary: Bool
    /// Version of her way of calculating the score.
    public var formula: Int
    /// The clock she counted the days with.
    public var timeZoneID: String
    /// When Serena wrote these numbers for the first time.
    public var takenAt: Date

    public init(day: DayKey, score: Int, parts: [String: Int], asleepMinutes: Int, needMinutes: Int, baseNeedMinutes: Int, debtMinutes: Int? = nil,
                bankMinutes: Int? = nil, fellAsleep: Date, wokeUp: Date, isDiary: Bool = false, formula: Int = SerenaFile.knownFormula,
                timeZoneID: String, takenAt: Date) {
        self.day = day
        self.score = score
        self.parts = parts
        self.asleepMinutes = asleepMinutes
        self.needMinutes = needMinutes
        self.baseNeedMinutes = baseNeedMinutes
        self.debtMinutes = debtMinutes
        self.bankMinutes = bankMinutes
        self.fellAsleep = fellAsleep
        self.wokeUp = wokeUp
        self.isDiary = isDiary
        self.formula = formula
        self.timeZoneID = timeZoneID
        self.takenAt = takenAt
    }

    /// Whether a day with this clock is the same day for her. After a flight she counts all nights with the new clock, and a night
    /// in Vienna can be a nap in Tokyo.
    public func isOnClock(of timeZone: TimeZone) -> Bool {
        guard let own = TimeZone(identifier: timeZoneID) else { return false }
        return own.secondsFromGMT(for: wokeUp) == timeZone.secondsFromGMT(for: wokeUp)
    }

    /// The same numbers, no matter when and in which of several equal time zones they were written.
    public func says(_ other: SerenaNight) -> Bool {
        var other = other
        other.takenAt = takenAt
        other.timeZoneID = timeZoneID
        return self == other
    }

    var log: NightLog {
        let awake = wokeUp.timeIntervalSince(fellAsleep) / 60 - Double(asleepMinutes)
        return NightLog(wakeDay: day.text, asleepAt: fellAsleep, wokeAt: wokeUp, awakeMinutes: awake >= 1 ? awake : nil, origin: .tapped)
    }
}

/// What Serena says about the night ahead.
public struct SerenaTonight: Codable, Equatable, Sendable {
    /// The morning after it.
    public var day: DayKey
    public var needMinutes: Int
    public var baseNeedMinutes: Int
    public var debtMinutes: Int?

    public init(day: DayKey, needMinutes: Int, baseNeedMinutes: Int, debtMinutes: Int? = nil) {
        self.day = day
        self.needMinutes = needMinutes
        self.baseNeedMinutes = baseNeedMinutes
        self.debtMinutes = debtMinutes
    }
}

/// Kept with a night whose numbers are Serena's, so its page can say so, also on the Mac.
public struct SerenaMark: Codable, Equatable, Sendable {
    public var takenAt: Date
    public var formula: Int
    /// Her grades by `SleepDriver.rawValue`.
    public var parts: [String: Int]
    /// Hera has no recording of this night. The time in bed isn't known then.
    public var isAlone: Bool
    public var isDiary: Bool
    /// Parts for which Hera's own numbers come to another grade. They can't be the reason for hers.
    public var unexplained: [String]

    public init(takenAt: Date, formula: Int, parts: [String: Int], isAlone: Bool, isDiary: Bool, unexplained: [String] = []) {
        self.takenAt = takenAt
        self.formula = formula
        self.parts = parts
        self.isAlone = isAlone
        self.isDiary = isDiary
        self.unexplained = unexplained
    }
}
