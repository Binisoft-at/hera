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

/// When the watch asks for the next moment in the background. watchOS gives an app with a complication about four an hour.
public enum NightLook {
    /// People wake up before their usual time, too. What is even earlier comes with Apple Health's own message about new sleep.
    static let early: TimeInterval = 45 * 60
    static let step: TimeInterval = 15 * 60
    /// Whoever is still asleep then, or took the watch off, gets the numbers from the iPhone.
    static let late: TimeInterval = 4 * 3_600

    /// - Parameters:
    ///   - isSettled: today's night is known and over.
    ///   - alarm: Serena's next alarm. It counts more than the habit.
    public static func next(isSettled: Bool, usualWake: (DayKey) -> ClockTime?, alarm: Date? = nil, now: Date, timeZone: TimeZone = .current) -> Date {
        let today = DayKey(now, timeZone: timeZone)
        func wake(_ day: DayKey) -> Date {
            if let alarm, DayKey(alarm, timeZone: timeZone) == day { return alarm }
            return (usualWake(day) ?? WakeState.Limits.morning).date(on: day, timeZone: timeZone)
        }
        for day in [today, today + 1] where !(day == today && isSettled) {
            let wake = wake(day)
            if now < wake.addingTimeInterval(-early) { return wake.addingTimeInterval(-early) }
            if now < wake.addingTimeInterval(late) { return now.addingTimeInterval(step) }
        }
        return wake(today + 1).addingTimeInterval(-early)
    }
}
