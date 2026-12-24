import Foundation
import HeraBase
import HeraSleep

/// Everything besides Apple Health that shows whether somebody is up.
public struct WakeSigns: Equatable, Sendable {
    public var now: Date
    /// Hera came to the front, on the iPhone.
    public var openedAt: Date?
    /// The iPhone is unlocked at this moment, so somebody is holding it.
    public var isPhoneInUse: Bool
    public var serena: SerenaWake?
    /// When the person usually wakes up on such a day.
    public var usualWake: ClockTime?

    public init(now: Date, openedAt: Date? = nil, isPhoneInUse: Bool = false, serena: SerenaWake? = nil, usualWake: ClockTime? = nil) {
        self.now = now
        self.openedAt = openedAt
        self.isPhoneInUse = isPhoneInUse
        self.serena = serena
        self.usualWake = usualWake
    }
}

/// Is the night over?
public enum WakeState: Equatable, Sendable {
    /// There is no night yet that could be over.
    case noNight
    /// Asleep, or awake for a moment in the middle of the night.
    case asleep
    case awake(Awake)

    public struct Awake: Equatable, Sendable {
        /// The end of the sleep.
        public var since: Date
        /// From when on the night can be talked about: a few minutes later, so that the last part of it has arrived.
        public var tellAt: Date
        public var sign: WakeSign

        public init(since: Date, tellAt: Date, sign: WakeSign) {
            self.since = since
            self.tellAt = tellAt
            self.sign = sign
        }

        /// Nothing but the time speaks for it, so nobody is disturbed by a sound.
        public var isQuiet: Bool { sign == .time }
    }
}

/// What gave it away.
public enum WakeSign: String, Codable, CaseIterable, Sendable {
    case alarm, serena, opened, phone, steps, workout, time

    public var text: String {
        switch self {
        case .alarm: tr("Serena's alarm was stopped", "Serenas Wecker wurde gestoppt")
        case .serena: tr("Serena knew that you were up", "Serena wusste, dass du wach bist")
        case .opened: tr("You opened Hera", "Du hast Hera geöffnet")
        case .phone: tr("You were using your iPhone", "Du hast dein iPhone benutzt")
        case .steps: tr("Your first steps", "Deine ersten Schritte")
        case .workout: tr("A workout had started", "Ein Training hatte begonnen")
        case .time: tr("Your usual time to wake up", "Deine übliche Aufwachzeit")
        }
    }
}

public extension WakeState {
    /// Design choices, all of them on the careful side: a message in the middle of the night is worse than one ten minutes late.
    enum Limits {
        /// Watch and iPhone need a moment until the last part of the night has arrived.
        static let settle: TimeInterval = 5 * 60
        /// The alarm has rung, but the sleep Apple Health knows ends long before: its last part is still on the way.
        static let missingPart: TimeInterval = 40 * 60
        static let missingPartWait: TimeInterval = 20 * 60
        /// Sleep after the alarm that is more than a slow start: fallen asleep again.
        static let dozing: TimeInterval = 15 * 60
        /// Waking up this much before the usual time still counts as the morning.
        static let early: TimeInterval = 45 * 60
        /// The same after a night that was long enough.
        static let earlyAfterEnough: TimeInterval = 2 * 3_600
        static let enoughShare = 0.75
        /// To the bathroom and back is less than this.
        static let someSteps = 30.0
        static let manySteps = 200.0
        /// Up before the morning: only after this long, and still moving.
        static let clearlyUp: TimeInterval = 20 * 60
        static let stillMoving: TimeInterval = 15 * 60
        /// Awake for this long with a sign of being up is up, whatever the clock says.
        static let longUp: TimeInterval = 90 * 60
        /// Without any sign.
        static let noSign: TimeInterval = 20 * 60
        /// Where the usual time isn't known yet.
        static let morning = ClockTime(minutes: 6 * 60)
        /// Nobody gets a message about the night before this.
        static let earliest = ClockTime(minutes: 4 * 60)
    }

    /// - Parameters:
    ///   - record: the results of today.
    ///   - health: today as Apple Health has it, for the steps since waking up.
    init(_ record: DayRecord, health: HealthDay?, signs: WakeSigns) {
        let now = signs.now, zone = record.timeZone
        guard let night = record.night, night.wokeUp <= now.addingTimeInterval(60) else { self = .noNight; return }
        guard now >= Limits.earliest.date(on: record.day, timeZone: zone) else { self = .asleep; return }
        let end = night.wokeUp, awakeFor = now.timeIntervalSince(end)
        let serena = signs.serena.flatMap { $0.day == record.day ? $0 : nil }

        // Who stops the alarm is up, unless there was more sleep after it.
        if let up = serena?.awakeAt, up <= now.addingTimeInterval(120), end <= up.addingTimeInterval(Limits.dozing) {
            let isPartMissing = up.timeIntervalSince(end) > Limits.missingPart
            let wait = isPartMissing ? Limits.missingPartWait : Limits.settle
            self = .awake(Awake(since: end, tellAt: max(now, up.addingTimeInterval(wait)), sign: serena?.isAlarm == true ? .alarm : .serena))
            return
        }

        let steps = Self.steps(health, from: end, to: now)
        let hasTrained = record.workouts.contains { $0.start >= end && $0.start <= now }
        let sign: WakeSign? = hasTrained ? .workout : steps.count >= Limits.someSteps ? .steps
            : signs.openedAt.map { $0 >= end && $0 <= now } == true ? .opened : signs.isPhoneInUse ? .phone : nil

        // An alarm that is still to ring says that the night isn't planned to be over.
        let alarm = signs.serena?.nextAlarm.flatMap { DayKey($0, timeZone: zone) == record.day && $0 > now ? $0 : nil }
        let usual = (signs.usualWake ?? Limits.morning).date(on: record.day, timeZone: zone)
        let isEnough = night.asleepMinutes >= Limits.enoughShare * Double(night.need.totalMinutes)
        let isMorning = alarm == nil && end >= usual.addingTimeInterval(-(isEnough ? Limits.earlyAfterEnough : Limits.early))

        if isMorning {
            let wait = sign == nil ? Limits.noSign : Limits.settle
            self = .awake(Awake(since: end, tellAt: max(now, end.addingTimeInterval(wait)), sign: sign ?? .time))
        } else if let sign, awakeFor >= Limits.longUp || awakeFor >= Limits.clearlyUp && (hasTrained || steps.count >= Limits.manySteps && steps.isGoingOn) {
            self = .awake(Awake(since: end, tellAt: now, sign: sign))
        } else {
            self = .asleep
        }
    }

    private static func steps(_ health: HealthDay?, from start: Date, to end: Date) -> (count: Double, isGoingOn: Bool) {
        guard let health, start < end else { return (0, false) }
        // The minute somebody wakes up in can still belong to the last turn in bed.
        let first = max(0, Int(start.timeIntervalSince(health.start) / 60) + 1), last = min(health.steps.count - 1, Int(end.timeIntervalSince(health.start) / 60))
        guard first <= last else { return (0, false) }
        var count = 0.0, latest: Int?
        for minute in first...last { if let steps = health.steps[minute], steps > 0 { count += steps; latest = minute } }
        return (count, latest.map { Double(last - $0) * 60 <= Limits.stillMoving } ?? false)
    }
}

/// The times the person wakes up at.
public enum WakeHabit {
    /// The middle of the last four weeks, workdays and weekends apart. nil with fewer than five mornings.
    public static func usual(_ wakeTimes: MetricSeries, on day: DayKey) -> ClockTime? {
        let known = (1...28).compactMap { back in wakeTimes[day - back].map { (day: day - back, minutes: $0) } }
        guard known.count >= 5 else { return nil }
        let alike = known.filter { $0.day.isWeekend == day.isWeekend }
        return Stats.median((alike.count >= 3 ? alike : known).map(\.minutes)).map { ClockTime(minutes: Int($0.rounded())) }
    }

    /// When Hera should ask iOS for a moment in the background. Only few of these moments are granted, so before a night the one that
    /// counts is the morning.
    /// - Parameters:
    ///   - alarm: Serena's next alarm.
    ///   - isNightKnown: today's night is there. While it is missing in the morning, for example because the iPhone was locked, an hour is
    ///     too long.
    public static func nextLook(_ wakeTimes: MetricSeries, alarm: Date? = nil, isNightKnown: Bool = true, now: Date, timeZone: TimeZone = .current) -> Date {
        let soon = now.addingTimeInterval(3_600), today = DayKey(now, timeZone: timeZone)
        if !isNightKnown {
            let wake = alarm.flatMap { DayKey($0, timeZone: timeZone) == today ? $0 : nil }
                ?? (self.usual(wakeTimes, on: today) ?? WakeState.Limits.morning).date(on: today, timeZone: timeZone)
            if (0..<NightLook.late).contains(now.timeIntervalSince(wake)) { return now.addingTimeInterval(NightLook.step) }
        }
        let usual = [today, today + 1].compactMap { day in self.usual(wakeTimes, on: day)?.date(on: day, timeZone: timeZone) }.first { $0 > now }
        guard let wake = alarm.flatMap({ $0 > now ? $0 : nil }) ?? usual, wake.timeIntervalSince(now) <= 11 * 3_600 else { return soon }
        return wake.addingTimeInterval(5 * 60)
    }
}
