import Foundation
import HeraBase
internal import SerenaCore

/// How the sleep engine reads the owner's week. The defaults are Serena's: with them (and the same goal) Hera
/// and Serena show the same number for the same night. A schedule changed in Serena has to be set here as well,
/// because the target bedtime is part of the score.
public struct SleepSettings: Codable, Equatable, Sendable {
    /// One morning of the week with the evening before it.
    public struct Morning: Codable, Equatable, Sendable, Identifiable {
        /// 1 = Monday … 7 = Sunday, the day of waking up.
        public var weekday: Int
        public var wake: ClockTime
        /// Lights out on the evening before (or after midnight).
        public var bedtime: ClockTime
        public var alarm: Bool

        public var id: Int { weekday }

        public init(weekday: Int, wake: ClockTime, bedtime: ClockTime, alarm: Bool) {
            self.weekday = weekday
            self.wake = wake
            self.bedtime = bedtime
            self.alarm = alarm
        }
    }

    /// A different plan for one morning.
    public struct OneOff: Codable, Equatable, Sendable {
        public var day: DayKey
        /// A new wake-up time; it also turns the alarm on.
        public var wake: ClockTime?
        public var withoutAlarm: Bool

        public init(day: DayKey, wake: ClockTime? = nil, withoutAlarm: Bool = false) {
            self.day = day
            self.wake = wake
            self.withoutAlarm = withoutAlarm
        }
    }

    public var week: [Morning]
    public var oneOffs: [OneOff]
    /// 1 = Monday … 7 = Sunday. A night before a free day without an alarm may end on its own, so it tells how
    /// much sleep the body takes.
    public var workdays: Set<Int>
    /// The wind-down starts this long before lights out.
    public var windDownMinutes: Int
    /// Apple Health sources in order of preference (bundle ids). Empty = Apple Watch first.
    public var sourcePriority: [String]
    public var ignoredSources: Set<String>
    /// Age for the healthy ranges of deep and REM sleep. nil = adult ranges, which Serena also uses until a birth year is
    /// entered there. `Person.sleepSettings(on:)` keeps the number up to date.
    public var ageForStageRanges: Int?
    /// The week is only a suggestion the person hasn't looked at yet. nil or false = their own.
    public var weekIsSuggested: Bool?

    public init(week: [Morning] = SleepSettings.defaultWeek, oneOffs: [OneOff] = [], workdays: Set<Int> = [1, 2, 3, 4, 5],
                windDownMinutes: Int = 45, sourcePriority: [String] = [], ignoredSources: Set<String> = [],
                ageForStageRanges: Int? = nil) {
        self.week = week
        self.oneOffs = oneOffs
        self.workdays = workdays
        self.windDownMinutes = windDownMinutes
        self.sourcePriority = sourcePriority
        self.ignoredSources = ignoredSources
        self.ageForStageRanges = ageForStageRanges
    }

    /// Serena's own default week, read from her package so the two can't drift apart.
    public static let defaultWeek: [Morning] = SerenaSettings.defaultSchedule.map {
        Morning(weekday: $0.weekday, wake: ClockTime(minutes: $0.wake), bedtime: ClockTime(minutes: $0.bedtime), alarm: $0.alarmOn)
    }

    /// A night as the learned week sees it, minutes after midnight.
    public struct KnownNight: Equatable, Sendable {
        /// The day of waking up.
        public var day: DayKey
        public var fellAsleep: Int
        public var wokeUp: Int

        public init(day: DayKey, fellAsleep: Int, wokeUp: Int) {
            self.day = day
            self.fellAsleep = fellAsleep
            self.wokeUp = wokeUp
        }
    }

    /// Four weekends.
    public static let learningDays = 28
    /// Workdays and free days each need this many before their times mean something.
    public static let learningNights = 3

    /// The week as it was lived in the four weeks before a day: medians, workdays and free days apart. Too few nights leave the default
    /// morning. The alarms stay the default ones, because the need reads from them which nights ended on their own.
    public static func learnedWeek(_ nights: [KnownNight], workdays: Set<Int>, before day: DayKey) -> [Morning] {
        func times(_ isWorkday: Bool) -> (wake: ClockTime, bedtime: ClockTime)? {
            let known = nights.filter { $0.day < day && $0.day >= day - learningDays && workdays.contains($0.day.weekday) == isWorkday }
            guard known.count >= learningNights, let wake = median(known.map(\.wokeUp)), let asleep = median(known.map(\.fellAsleep)) else { return nil }
            // Falling asleep takes 5 to 20 minutes when it goes well.
            return (ClockTime(minutes: roundedToFive(wake)), ClockTime(minutes: roundedToFive(asleep - 15)))
        }
        let work = times(true), free = times(false)
        return defaultWeek.map { morning in
            guard let known = workdays.contains(morning.weekday) ? work : free else { return morning }
            return Morning(weekday: morning.weekday, wake: known.wake, bedtime: known.bedtime, alarm: morning.alarm)
        }
    }

    /// The middle of clock times: 23:50, 00:10 and 00:30 give 00:10.
    private static func median(_ times: [Int]) -> Double? {
        // Times spread evenly around the clock have no middle; then the first one is as good a start as any.
        guard let center = ClockMinutes.mean(times) ?? times.first else { return nil }
        return Stats.median(times.map { Double(ClockMinutes.signedDifference($0, center)) }).map { Double(center) + $0 }
    }

    private static func roundedToFive(_ minutes: Double) -> Int { Int((minutes / 5).rounded()) * 5 }

    /// Serena's default sleep goal, 8 hours.
    public static let defaultGoalMinutes = SerenaSettings().sleepGoalMinutes

    /// The goal the engine works with: the person's own or the default, kept between 3 and 16 hours so a typing
    /// mistake can't produce an absurd plan.
    public static func goalMinutes(_ profile: Profile) -> Int {
        guard let goal = profile.sleepGoalMinutes, goal > 0 else { return defaultGoalMinutes }
        return min(max(goal, 180), 960)
    }

    func serena(goalMinutes: Int) -> SerenaSettings {
        var result = SerenaSettings()
        result.sleepGoalMinutes = goalMinutes
        result.schedule = (1...7).map { weekday in
            week.first { $0.weekday == weekday }.map {
                ScheduleDay(weekday: weekday, wake: $0.wake.minutes, bedtime: $0.bedtime.minutes, alarmOn: $0.alarm)
            } ?? SerenaSettings.defaultSchedule[weekday - 1]
        }
        result.overrides = oneOffs.map { AlarmOverride(wakeDay: $0.day.text, wake: $0.wake?.minutes, skip: $0.withoutAlarm) }
        result.workdays = workdays.sorted()
        result.windDownMinutes = min(max(windDownMinutes, 0), 240)
        result.sourcePriority = sourcePriority
        result.ignoredSources = ignoredSources.sorted()
        return result
    }
}

/// Bed times the person tapped or typed, for example from Serena's diary. Apple Watch writes when you slept but
/// not when you lay down, so without them the time to fall asleep stays unknown. A night Apple Health doesn't
/// know is built from them alone.
public struct SleepNote: Codable, Equatable, Sendable {
    /// Lights out.
    public var lightsOut: Date?
    /// Falling asleep, when the person knows it.
    public var fellAsleep: Date?
    public var wokeUp: Date?
    public var gotUp: Date?
    /// Known time awake during the night.
    public var awakeMinutes: Double?

    public init(lightsOut: Date? = nil, fellAsleep: Date? = nil, wokeUp: Date? = nil, gotUp: Date? = nil,
                awakeMinutes: Double? = nil) {
        self.lightsOut = lightsOut
        self.fellAsleep = fellAsleep
        self.wokeUp = wokeUp
        self.gotUp = gotUp
        self.awakeMinutes = awakeMinutes
    }

    func log(wakeDay: DayKey) -> NightLog {
        func plausible(_ date: Date?) -> Date? { date.flatMap { $0.timeIntervalSince1970.isFinite ? $0 : nil } }
        return NightLog(wakeDay: wakeDay.text, inBedAt: plausible(lightsOut), asleepAt: plausible(fellAsleep),
                        wokeAt: plausible(wokeUp), outOfBedAt: plausible(gotUp),
                        awakeMinutes: awakeMinutes.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }, origin: .tapped)
    }
}
