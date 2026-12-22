import Foundation
import HeraBase
import HeraReadiness

/// Everything a row or tile shows about one metric on one day: the value, what is usual for the person, and a small line.
/// The six vitals take their range from the Health Monitor, so a tile never contradicts it.
public struct MetricGlance: Equatable, Identifiable, Sendable {
    public var metric: MetricID
    /// The day the value belongs to: the wanted day, or the last one before it that has a value.
    public var day: DayKey?
    public var value: Double?
    public var range: UsualRange
    /// The last weeks, oldest first, for the small line.
    public var line: [Double?]
    /// True when the value is from an earlier day.
    public var isOlder: Bool

    public var id: MetricID { metric }
    public var valueText: String { metric.text(value) }
    public var usual: ClosedRange<Double>? {
        guard let low = range.low, let high = range.high, low <= high else { return nil }
        return low...high
    }

    /// "Normal", "Lower". nil for metrics that don't get a word: more steps than usual are neither good nor bad.
    public var status: RangeStatus? {
        metric.info.hasUsualRange && value != nil && !isOlder ? range.status : nil
    }

    /// "Usually 43 ms", or nil while there is too little to compare with.
    public var usualText: String? {
        guard range.days >= 7, let median = range.median else { return nil }
        return tr("Usually \(metric.text(median))", "Sonst \(metric.text(median))")
    }

    /// - Parameter within: days to look at, `day` included. Weight and VO₂ max don't come every day.
    public init(_ metric: MetricID, series: MetricSeries, tile: HealthMonitor.Tile? = nil, on day: DayKey, lineDays: Int = 28, within: Int? = nil) {
        self.metric = metric
        let reach = within ?? (metric.info.daily == .latest ? 90 : 1)
        let latest = series.latest(on: day, within: reach)
        value = latest?.value
        self.day = latest?.day
        isOlder = latest.map { $0.day < day } ?? false
        line = series.values(from: day - (lineDays - 1), to: day)
        if let tile, tile.range.value != nil, !isOlder {
            range = tile.range
        } else {
            let end = latest?.day ?? day
            range = UsualRange(value: latest?.value, history: series.values(from: end - 60, to: end - 1).compactMap { $0 }, priorSD: nil)
        }
    }
}
