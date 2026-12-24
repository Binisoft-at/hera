import Foundation

/// The Biological Age week by week next to the own age, cut into stretches that are younger or older than it.
public struct BioTrend: Equatable, Sendable {
    public struct Point: Equatable, Identifiable, Sendable {
        public var week: DayKey
        /// Biological Age and own age on that Monday.
        public var age: Double
        public var own: Double
        public var id: Int { week.number }
    }

    /// A corner of a drawn stretch. `day` has decimals where the two lines cross between two Mondays.
    public struct Corner: Equatable, Sendable {
        public var day: Double
        public var age: Double
        public var own: Double
    }

    /// Weeks in a row on the same side of the own age. One corner alone is a week without neighbours.
    public struct Stretch: Equatable, Identifiable, Sendable {
        public var id: Int
        public var isYounger: Bool
        public var corners: [Corner]
    }

    /// Something new that moved the number between two Mondays.
    public struct Event: Equatable, Identifiable, Sendable {
        public var day: DayKey
        public var reasons: [BioUpdateReason]
        public var id: Int { day.number }
    }

    public var from: DayKey
    public var to: DayKey
    public var points: [Point]
    public var stretches: [Stretch]
    /// The own age at both ends of the chart. Empty without a point.
    public var ownLine: [Corner]
    public var events: [Event]
    /// Four whole years that contain both lines.
    public var axis: [Double]

    /// Three Mondays without a number in between break the line.
    static let widestGap = 21
    static let mostEvents = 5
    private static let daysPerYear = 365.2425

    /// Years between the first and the last point.
    public var change: Double? {
        guard points.count > 1, let first = points.first, let last = points.last else { return nil }
        return last.age - first.age
    }

    /// The dates below the chart, chosen like in every other chart.
    public var scale: ChartData { ChartData(from: from, to: to, bucketDays: 7, points: [], average: nil, axis: axis) }

    public func nearest(to day: DayKey) -> Point? { points.min { abs($0.week - day) < abs($1.week - day) } }

    public static func make(_ results: [BioAgeResult], range: ChartRange, end: DayKey) -> BioTrend {
        let known = results.filter { $0.heraAge != nil && $0.calendarAge != nil && $0.week <= end }
        let from = range.days.map { end - ($0 - 1) } ?? min(known.first?.week ?? end, end - 27)
        let shown = known.filter { $0.week >= from }
        let points = shown.compactMap { result -> Point? in
            guard let age = result.heraAge, let own = result.calendarAge else { return nil }
            return Point(week: result.week, age: age, own: own)
        }
        var ownLine: [Corner] = []
        if let last = points.last {
            for day in [from, end + 1] {
                let own = last.own + Double(day - last.week) / daysPerYear
                ownLine.append(Corner(day: Double(day.number), age: own, own: own))
            }
        }
        let ages = points.map { $0.age } + ownLine.map { $0.own }
        return BioTrend(from: from, to: end, points: points, stretches: stretches(points), ownLine: ownLine,
                        events: events(shown, length: end - from + 1),
                        axis: axis(low: ages.min() ?? 0, high: ages.max() ?? 0))
    }

    /// Four whole years. Steps of three are allowed here, unlike in other charts: from two to five a third of the height would stay empty.
    static func axis(low: Double, high: Double) -> [Double] {
        for step in [2.0, 3, 4, 5, 10, 15, 20] {
            let first = (low / step).rounded(.down) * step
            if first + 3 * step >= high { return (0..<4).map { first + Double($0) * step } }
        }
        return ChartData.axis(low: low, high: high, minimumSpan: 6, isWhole: true)
    }

    private static func stretches(_ points: [Point]) -> [Stretch] {
        var all: [Stretch] = []
        for (index, point) in points.enumerated() {
            let corner = Corner(day: Double(point.week.number), age: point.age, own: point.own), isYounger = point.age < point.own
            guard index > 0, point.week - points[index - 1].week <= widestGap, let last = all.indices.last, let before = all[last].corners.last else {
                all.append(Stretch(id: all.count, isYounger: isYounger, corners: [corner]))
                continue
            }
            if all[last].isYounger == isYounger {
                all[last].corners.append(corner)
                continue
            }
            // Both stretches meet exactly where the lines cross.
            let gap = before.age - before.own, next = corner.age - corner.own, share = gap / (gap - next)
            let own = before.own + (corner.own - before.own) * share
            let crossing = Corner(day: before.day + (corner.day - before.day) * share, age: own, own: own)
            all[last].corners.append(crossing)
            all.append(Stretch(id: all.count, isYounger: isYounger, corners: [crossing, corner]))
        }
        return all
    }

    /// The newest first, and only as many as fit next to each other.
    private static func events(_ results: [BioAgeResult], length: Int) -> [Event] {
        var kept: [Event] = []
        for result in results.reversed() where !result.updates.isEmpty && kept.count < mostEvents {
            if let last = kept.last, Double(last.day - result.week) < Double(length) * 0.08 { continue }
            kept.append(Event(day: result.week, reasons: result.updates))
        }
        return kept.reversed()
    }
}
