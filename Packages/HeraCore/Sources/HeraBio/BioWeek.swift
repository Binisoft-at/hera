import Foundation
import HeraBase

/// Biological Age changes once a week: every Monday at 04:00 local time, for the week that ended on Sunday.
/// Only new blood values, answers and hand-measured values change it in between.
public enum BioWeek {
    /// Late enough that Sunday's last samples have arrived.
    public static let updateTime = ClockTime(minutes: 4 * 60)
    /// Averages look at four whole weeks, so weekdays and weekends weigh the same.
    /// Data quality counts the days with data in the same window.
    public static let windowDays = 28

    /// The day Hera works with at a moment: until 04:00 it is still yesterday.
    public static func day(at now: Date, timeZone: TimeZone = .current) -> DayKey {
        let today = DayKey(now, timeZone: timeZone)
        return ClockTime(now, timeZone: timeZone) < updateTime ? today - 1 : today
    }

    /// The Monday whose result is shown on a day.
    public static func update(for day: DayKey) -> DayKey { day.weekStart }

    /// The next Monday on which the result changes. Always after `day`.
    public static func nextUpdate(after day: DayKey) -> DayKey { day.weekStart + 7 }

    /// 1…7 days until the next update.
    public static func daysUntilUpdate(from day: DayKey) -> Int { nextUpdate(after: day) - day }

    /// The Sunday that ends the data of this day's result.
    public static func dataEnd(for day: DayKey) -> DayKey { day.weekStart - 1 }

    /// The 28 days the averages of this day's result cover.
    public static func window(for day: DayKey) -> ClosedRange<DayKey> {
        let end = dataEnd(for: day)
        return (end - (windowDays - 1))...end
    }

    /// "Next update in 3 days".
    public static func nextUpdateText(from day: DayKey) -> String {
        let days = daysUntilUpdate(from: day)
        return days == 1 ? tr("Next update tomorrow", "Nächstes Update morgen")
            : tr("Next update in \(days) days", "Nächstes Update in \(days) Tagen")
    }
}
