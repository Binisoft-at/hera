import Foundation
import HeraBase
import HeraReadiness

/// What was usual through the days of a chart. The normal itself moves, with training, with age, with a calmer winter.
public struct UsualBand: Equatable, Sendable {
    public struct Point: Equatable, Identifiable, Sendable {
        public var day: DayKey
        public var low: Double
        public var high: Double
        /// Points with the same number belong together; a gap starts a new piece.
        public var segment: Int
        public var id: Int { day.number }
    }

    public var points: [Point]
    /// Days from one point to the next.
    public var step: Int

    /// The range changes slowly, so a year needs no median for every single day.
    static let mostPoints = 90

    public init(points: [Point] = [], step: Int = 1) {
        self.points = points
        self.step = step
    }

    /// The range of every day comes from the 60 days before it, exactly as the word next to the number does.
    /// Empty for metrics without a usual range.
    /// - Parameter known: ranges of the Health Monitor. They win: HRV is compared only with nights that were measured in the same way,
    ///   and the series doesn't say which ones those are.
    public init(_ metric: MetricID, series: MetricSeries, from: DayKey, to: DayKey, hrvKind: HRVKind? = nil, known: [DayKey: UsualRange] = [:]) {
        self.init()
        guard metric.info.hasUsualRange, from <= to else { return }
        let length = to - from
        step = max(1, Int((Double(length) / Double(Self.mostPoints)).rounded(.up)))
        // The last day is always there, whatever the step.
        let days = stride(from: length, through: 0, by: -step).reversed().map { from + $0 }
        var segment = 0
        for day in days {
            let range = known[day] ?? UsualRange.of(metric, on: day, hrvKind: hrvKind ?? .sdnn, value: { series[$0] })
            guard let low = range?.low, let high = range?.high, low < high else {
                segment += 1
                continue
            }
            points.append(Point(day: day, low: low, high: high, segment: segment))
        }
    }

    /// What was usual on a day. In a long chart it is the nearest day that was worked out.
    public func range(on day: DayKey) -> ClosedRange<Double>? {
        guard let nearest = points.min(by: { abs($0.day - day) < abs($1.day - day) }), abs(nearest.day - day) < step else { return nil }
        return nearest.low...nearest.high
    }

    /// The part that fits into a chart. Days whose whole range lies outside leave a gap.
    public func clipped(to axis: ClosedRange<Double>) -> [Point] {
        var result: [Point] = [], gaps = 0
        for point in points {
            let low = max(point.low, axis.lowerBound), high = min(point.high, axis.upperBound)
            guard low < high else { gaps += 1; continue }
            result.append(Point(day: point.day, low: low, high: high, segment: point.segment + gaps))
        }
        return result
    }
}
