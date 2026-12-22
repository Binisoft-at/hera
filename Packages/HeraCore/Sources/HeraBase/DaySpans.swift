import Foundation

/// Which moments belong to which calendar day, also around a flight.
///
/// A day keeps the time zone it was first read in. If all days were read again in the zone the phone is in now, the last
/// night at home would disappear after a flight to the west, and an evening would count on two days after one to the east.
/// A day lasts at least until its own midnight. The day of a flight to the west goes on until the next one begins, and the
/// day after a flight to the east begins when the one before it is over. So every moment belongs to exactly one day.
public struct DaySpans: Sendable {
    public struct Span: Equatable, Sendable {
        public var day: DayKey
        public var timeZone: TimeZone
        public var start: Date
        public var end: Date

        public var interval: DateInterval { DateInterval(start: start, end: end) }
        /// Minutes from the day's own midnight to its end: the length of the minute tracks in `HealthDay`.
        public var minuteCount: Int { max(0, Int((end.timeIntervalSince(day.start(in: timeZone)) / 60).rounded())) }
    }

    /// Oldest first. Each begins where the one before it ends.
    public let spans: [Span]

    /// - Parameters:
    ///   - known: time zones of days that were read before. Days after today don't count: on a flight to the west the phone may
    ///     have seen tomorrow already.
    ///   - today: today where the phone is now.
    ///   - current: the phone's time zone, for today and for days nothing is known about.
    public init(from first: DayKey, to last: DayKey, known: [DayKey: TimeZone] = [:], today: DayKey, current: TimeZone) {
        let earlier = known.keys.filter { $0 < today }.sorted()
        func zone(_ day: DayKey) -> TimeZone {
            if day <= today, let own = known[day] { return own }
            // A day that nobody looked at was most likely spent where the day before it was.
            guard day < today, let near = earlier.last(where: { $0 < day }) ?? earlier.first else { return current }
            return known[near] ?? current
        }
        var result: [Span] = []
        for day in DayKey.range(first, last) {
            let own = zone(day), begin = day.start(in: own)
            let start = result.last?.end ?? max(begin, (day - 1).end(in: zone(day - 1)))
            result.append(Span(day: day, timeZone: own, start: start, end: max(start, day.end(in: own), (day + 1).start(in: zone(day + 1)))))
        }
        spans = result
    }

    public subscript(day: DayKey) -> Span? {
        guard let first = spans.first, spans.indices.contains(day - first.day) else { return nil }
        return spans[day - first.day]
    }

    /// The day a moment belongs to, nil outside of all of them.
    public func day(of date: Date) -> DayKey? {
        guard let first = spans.first, date >= first.start else { return nil }
        var low = 0, high = spans.count
        while low < high {
            let middle = (low + high) / 2
            if spans[middle].end <= date { low = middle + 1 } else { high = middle }
        }
        return low < spans.count ? spans[low].day : nil
    }

    public var interval: DateInterval? {
        guard let first = spans.first, let last = spans.last else { return nil }
        return DateInterval(start: first.start, end: last.end)
    }

    /// Neighbouring days of the same length, so that totals of many days can be asked for at once.
    public var evenStretches: [(interval: DateInterval, minutesPerDay: Int)] {
        var result: [(interval: DateInterval, minutesPerDay: Int)] = []
        for span in spans where span.interval.duration >= 60 {
            let minutes = Int((span.interval.duration / 60).rounded())
            if let last = result.last, last.minutesPerDay == minutes, last.interval.end == span.start {
                result[result.count - 1].interval.end = span.end
            } else {
                result.append((span.interval, minutes))
            }
        }
        return result
    }
}
