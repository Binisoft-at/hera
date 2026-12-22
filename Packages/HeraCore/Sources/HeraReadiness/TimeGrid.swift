import Foundation
import HeraBase

/// Quarter hours and minutes as absolute time, so clock changes and travel can't shift anything.
/// All time zones differ from UTC by multiples of 15 minutes, so these quarter hours are the local ones too.
enum TimeGrid {
    static let binSeconds = Double(ReadinessConstants.Stress.binMinutes) * 60

    enum Rounding { case nearest, up }

    static func quarter(_ date: Date, _ rounding: Rounding = .nearest) -> Date {
        let bins = date.timeIntervalSince1970 / binSeconds
        guard bins.isFinite else { return Date(timeIntervalSince1970: 0) }
        return Date(timeIntervalSince1970: (rounding == .nearest ? bins.rounded() : bins.rounded(.up)) * binSeconds)
    }

    /// A whole number between 0 and `limit`, whatever comes in.
    static func index(_ value: Double, limit: Int) -> Int {
        guard value.isFinite else { return value == .infinity ? limit : 0 }
        return Int(Stats.clamp(value, 0, Double(limit)))
    }

    /// Sorted and without overlaps, so a moment recorded by two apps counts once.
    static func merged(_ intervals: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) where interval.duration > 0 {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }

    /// For each minute after `start`: is its middle inside one of the intervals?
    static func minuteMask(start: Date, count: Int, intervals: [DateInterval]) -> [Bool] {
        var mask = [Bool](repeating: false, count: max(0, count))
        for interval in intervals {
            let first = index((interval.start.timeIntervalSince(start) / 60 - 0.5).rounded(.up), limit: mask.count)
            let last = index((interval.end.timeIntervalSince(start) / 60 - 0.5).rounded(.up), limit: mask.count)
            for minute in first..<max(first, last) { mask[minute] = true }
        }
        return mask
    }

    static func contains(_ intervals: [DateInterval], _ date: Date) -> Bool {
        intervals.contains { $0.start <= date && date <= $0.end }
    }

    /// Seconds two spans share.
    static func overlap(_ a: DateInterval, _ start: Date, _ end: Date) -> Double {
        max(0, min(a.end, end).timeIntervalSince(max(a.start, start)))
    }
}

extension ClosedRange where Bound == Double {
    /// The value when it is a believable reading, else nil.
    func plausible(_ value: Double?) -> Double? {
        guard let value, value.isFinite, contains(value) else { return nil }
        return value
    }
}
