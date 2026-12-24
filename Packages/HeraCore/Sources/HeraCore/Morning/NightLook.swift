import Foundation
import HeraBase

public extension WakeState {
    /// Until when Sleep and Recovery can still change because the night may go on. nil when it is over.
    func settlesAt(_ record: DayRecord, now: Date) -> Date? {
        switch self {
        case .noNight: nil
        case .asleep: record.night.map { $0.wokeUp.addingTimeInterval(Limits.longUp) }.flatMap { $0 > now ? $0 : nil }
        case .awake(let awake): awake.tellAt > now ? awake.tellAt : nil
        }
    }

    /// The night is known and over.
    func isSettled(at now: Date) -> Bool {
        if case .awake(let awake) = self { awake.tellAt <= now } else { false }
    }
}

public extension HeraSnapshot {
    /// For the log: calculated within a quarter of an hour. Never the minutes, because with the time of the line they would say when somebody
    /// woke up.
    var isNightOnTime: Bool { nightEnd.map { updatedAt.timeIntervalSince($0) < 15 * 60 } ?? false }
}

/// When the watch asks for the next moment in the background. watchOS gives an app with a complication about four an hour.
public enum NightLook {
    /// People wake up before their usual time, too. What is even earlier comes with Apple Health's own message about new sleep.
    static let early: TimeInterval = 45 * 60
    static let step: TimeInterval = 15 * 60
    /// Whoever is still asleep then, or took the watch off, gets the numbers from the iPhone.
    static let late: TimeInterval = 4 * 3_600
    /// A night that is over can still go on: up for a moment early in the morning, or its last part comes late.
    static let afterAll: TimeInterval = 3_600
    /// The last part of a night often grows by a few minutes. That changes no score.
    static let someMinutes: TimeInterval = 5 * 60

    /// - Parameters:
    ///   - isSettled: today's night is known and over. The looks go on until an hour after the usual time all the same.
    ///   - alarm: Serena's next alarm. It counts more than the habit.
    public static func next(isSettled: Bool, usualWake: (DayKey) -> ClockTime?, alarm: Date? = nil, now: Date, timeZone: TimeZone = .current) -> Date {
        let today = DayKey(now, timeZone: timeZone)
        func wake(_ day: DayKey) -> Date {
            if let alarm, DayKey(alarm, timeZone: timeZone) == day { return alarm }
            return (usualWake(day) ?? WakeState.Limits.morning).date(on: day, timeZone: timeZone)
        }
        for day in [today, today + 1] {
            let wake = wake(day), last = day == today && isSettled ? afterAll : late
            if now < wake.addingTimeInterval(-early) { return wake.addingTimeInterval(-early) }
            if now < wake.addingTimeInterval(last) { return now.addingTimeInterval(step) }
        }
        return wake(today + 1).addingTimeInterval(-early)
    }

    /// Is there a reason to read and calculate everything?
    /// - Parameters:
    ///   - sleep: what Apple Health knows about yesterday and today.
    ///   - end: when the night ended that is known and over. nil while there is none. Sleep that ends before noon still belongs to the
    ///     night, like in `NightBuilder`. Later sleep long after it is a nap.
    public static func isWorthIt(_ sleep: [SleepSegmentRecord], after end: Date?, now: Date, timeZone: TimeZone = .current) -> Bool {
        let noon = ClockTime(minutes: 12 * 60).date(on: DayKey(now, timeZone: timeZone), timeZone: timeZone)
        return sleep.contains { part in
            guard part.stage != .inBed, part.stage != .awake else { return false }
            guard let end else { return part.end > now.addingTimeInterval(-16 * 3_600) }
            return part.end > end.addingTimeInterval(someMinutes) && (part.start < end.addingTimeInterval(WakeState.Limits.longUp) || part.end < noon)
        }
    }
}
