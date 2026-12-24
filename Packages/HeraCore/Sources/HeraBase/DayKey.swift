import Foundation

/// A calendar day without a time zone, stored as "2026-12-22".
/// Arithmetic is done on whole days, so summer time and travel can't move a day.
public struct DayKey: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    /// Days since 1970-01-01.
    public let number: Int

    public init(number: Int) { self.number = number }

    public init(year: Int, month: Int, day: Int) {
        // Howard Hinnant's days-from-civil algorithm.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let shifted = (month + 9) % 12
        let dayOfYear = (153 * shifted + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        number = era * 146_097 + dayOfEra - 719_468
    }

    /// nil unless the text is a real date in the form yyyy-MM-dd.
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        self.init(year: year, month: month, day: day)
        let back = civil
        guard back.year == year, back.month == month, back.day == day else { return nil }
    }

    public init(_ date: Date, timeZone: TimeZone = .current) {
        let local = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        number = Int((local / 86_400).rounded(.down))
    }

    public static func today(timeZone: TimeZone = .current, now: Date = Date()) -> DayKey {
        DayKey(now, timeZone: timeZone)
    }

    public var civil: (year: Int, month: Int, day: Int) {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let mp = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }

    public var year: Int { civil.year }
    public var month: Int { civil.month }
    public var dayOfMonth: Int { civil.day }

    /// 1 = Monday … 7 = Sunday.
    public var weekday: Int { ((number + 3) % 7 + 7) % 7 + 1 }
    public var isWeekend: Bool { weekday >= 6 }

    /// The Monday of this day's week.
    public var weekStart: DayKey { DayKey(number: number - (weekday - 1)) }
    public var monthStart: DayKey { let c = civil; return DayKey(year: c.year, month: c.month, day: 1) }

    public var text: String {
        let c = civil
        return String(format: "%04d-%02d-%02d", c.year, c.month, c.day)
    }
    public var description: String { text }

    public static func + (day: DayKey, days: Int) -> DayKey { DayKey(number: day.number + days) }
    public static func - (day: DayKey, days: Int) -> DayKey { DayKey(number: day.number - days) }
    /// Whole days from `b` to `a`.
    public static func - (a: DayKey, b: DayKey) -> Int { a.number - b.number }
    public static func < (a: DayKey, b: DayKey) -> Bool { a.number < b.number }

    /// The days from `first` to `last`, both included, oldest first. Empty when `last` is before `first`.
    public static func range(_ first: DayKey, _ last: DayKey) -> [DayKey] {
        guard first <= last else { return [] }
        return (first.number...last.number).map(DayKey.init(number:))
    }

    /// The `count` days that end with this day, oldest first.
    public func lastDays(_ count: Int) -> [DayKey] {
        guard count > 0 else { return [] }
        return DayKey.range(self - (count - 1), self)
    }

    /// The first moment of the day in a time zone.
    public func start(in timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = civil
        let noon = calendar.date(from: DateComponents(year: c.year, month: c.month, day: c.day, hour: 12))
            ?? Date(timeIntervalSince1970: Double(number) * 86_400 + 43_200)
        return calendar.startOfDay(for: noon)
    }

    /// The moment the day ends (the start of the next one).
    public func end(in timeZone: TimeZone = .current) -> Date { (self + 1).start(in: timeZone) }

    public func interval(in timeZone: TimeZone = .current) -> DateInterval {
        DateInterval(start: start(in: timeZone), end: end(in: timeZone))
    }

    /// Real length of the local day in minutes: 1,440, or 1,380 / 1,500 when the clock changes.
    public func minuteCount(in timeZone: TimeZone = .current) -> Int {
        Int((end(in: timeZone).timeIntervalSince(start(in: timeZone)) / 60).rounded())
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let day = DayKey(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a day: \(text)"))
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

/// "HH:mm" as minutes after midnight, 0…1439.
public struct ClockTime: Hashable, Comparable, Codable, Sendable {
    public let minutes: Int

    public init(minutes: Int) { self.minutes = ((minutes % 1_440) + 1_440) % 1_440 }

    public init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]), (0...24).contains(h), (0...59).contains(m),
              h < 24 || m == 0 else { return nil }
        self.init(minutes: h * 60 + m)
    }

    public init(_ date: Date, timeZone: TimeZone = .current) {
        let local = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        self.init(minutes: Int((local / 60).rounded(.down)) % 1_440)
    }

    public var text: String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
    /// The hour alone, for the axis of a chart: "06".
    public var axisText: String { String(format: "%02d", minutes / 60) }

    /// Minutes relative to midnight, −720…719, so 23:30 is −30 and 00:30 is 30.
    public var aroundMidnight: Int { minutes >= 720 ? minutes - 1_440 : minutes }

    public static func < (a: ClockTime, b: ClockTime) -> Bool { a.minutes < b.minutes }

    /// The moment on a day (the first one when the clock is set back).
    public func date(on day: DayKey, timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = day.civil
        return calendar.date(from: DateComponents(year: c.year, month: c.month, day: c.day, hour: minutes / 60, minute: minutes % 60))
            ?? day.start(in: timeZone).addingTimeInterval(Double(minutes) * 60)
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let time = ClockTime(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a time: \(text)"))
        }
        self = time
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
