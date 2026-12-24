import Foundation
import HeraBase
import HeraReadiness

/// Everything a row or tile shows about one metric on one day: the value, what is usual for the person, and a small line.
/// The six vitals take their range from the Health Monitor, so a tile never contradicts it.
public struct MetricGlance: Equatable, Identifiable, Sendable {
    /// The word next to a value and the role of its colour.
    public struct Word: Equatable, Sendable {
        public var text: String
        /// nil where the word says it all: "Good", "A little debt".
        public var symbol: String?
        public var tone: RangeTone
        /// "Higher, worth a look", for people who can't see the colour.
        public var spoken: String { [text, symbol == nil ? nil : tone.title].compactMap { $0 }.joined(separator: ", ") }
    }

    public var metric: MetricID
    /// The day the value belongs to: the wanted day, or the last one before it that has a value.
    public var day: DayKey?
    public var value: Double?
    public var range: UsualRange
    /// The last weeks, oldest first, for the small line. Values that are measured now and then come without the days in between.
    public var line: [Double?]
    /// True when the value is from an earlier day.
    public var isOlder: Bool
    /// Where the value has been heading lately. nil while there are too few values.
    public var trend: RangeTrend?

    public var id: MetricID { metric }
    /// Biological Age is an estimate and says so with the same sign as on its own page.
    public var valueText: String { (metric == .biologicalAge && value != nil ? "≈\u{00A0}" : "") + metric.text(value) }
    public var usual: ClosedRange<Double>? {
        guard let low = range.low, let high = range.high, low <= high else { return nil }
        return low...high
    }

    /// One value is no line, however many days there are around it.
    public var hasLine: Bool { line.compactMap { $0 }.count > 1 }

    /// "Normal", "Lower". nil for metrics that don't get a word: more steps than usual are neither good nor bad.
    public var status: RangeStatus? {
        metric.info.hasUsualRange && value != nil && !isOlder ? range.status : nil
    }

    /// "Usually 43 ms", or nil while there is too little to compare with.
    public var usualText: String? {
        // Who trains twice a week has a usual day of zero minutes. That says nothing next to a workout.
        guard metric.info.daily != .sum || baseline != 0 else { return nil }
        return baseline.map { tr("Usually \(metric.text($0))", "Sonst \(metric.text($0))") }
    }

    /// The middle of the last 60 days: the number people call their baseline. nil with fewer than seven days, and for blood pressure:
    /// its middle value covers three months and stands in `BloodPressureSummary`.
    public var baseline: Double? {
        guard !Self.isBloodPressure(metric), range.days >= ReadinessConstants.UsualRange.minimumDays else { return nil }
        return range.median
    }

    private static func isBloodPressure(_ metric: MetricID) -> Bool { metric == .systolic || metric == .diastolic }

    /// How many days a value is shown for, its own day included. Weight and VO₂max don't come every day.
    public static func reach(_ metric: MetricID) -> Int {
        if isBloodPressure(metric) { return BloodPressureSummary.reach }
        return metric.info.daily == .latest || metric.info.isMeasuredNowAndThen ? 90 : 1
    }

    /// The word next to the value: against the usual range, or on the metric's own scale where it has no usual range.
    /// - Parameter isRunning: the day still goes on, so a number that grows until the evening isn't judged yet.
    public func word(on scale: MetricScale?, isRunning: Bool = false) -> Word? {
        guard let value else { return nil }
        // Little energy in the evening is as it should be.
        let isJudged = metric != .energy && !(isRunning && metric.info.movesAllDay)
        if let status { return Word(text: status.title(for: metric), symbol: status.symbol, tone: isJudged ? status.tone(for: metric) : .quiet) }
        guard !metric.info.hasUsualRange, let zone = scale?.zone(at: value), !zone.title.isEmpty else { return nil }
        return Word(text: zone.title, tone: isJudged ? zone.tone.role : .quiet)
    }

    /// - Parameters:
    ///   - within: days to look at, `day` included. nil for the usual `reach`.
    ///   - hrvKind: how HRV was measured, `RecoveryDay.hrvKind`. Only for the spread while there are few nights.
    public init(_ metric: MetricID, series: MetricSeries, tile: HealthMonitor.Tile? = nil, on day: DayKey, lineDays: Int = 28, within: Int? = nil,
                hrvKind: HRVKind? = nil) {
        self.metric = metric
        let latest = series.latest(on: day, within: within ?? Self.reach(metric))
        value = latest?.value
        self.day = latest?.day
        isOlder = latest.map { $0.day < day } ?? false
        let end = latest?.day ?? day
        if let tile, tile.range.value != nil, !isOlder {
            range = tile.range
        } else if let usual = UsualRange.of(metric, on: end, hrvKind: hrvKind ?? .sdnn, value: { series[$0] }) {
            range = usual
        } else {
            range = UsualRange(value: latest?.value, history: series.values(from: end - 60, to: end - 1).compactMap { $0 }, priorSD: nil)
        }
        line = Self.line(metric, series: series, on: day, days: lineDays)
        guard metric.info.isMeasuredNowAndThen else {
            trend = range.trend
            return
        }
        typealias Slow = ReadinessConstants.SlowTrend
        let readings = series.readings(until: day)
        let isFresh = readings.last.map { day - $0.day <= Slow.freshDays } ?? false
        trend = isFresh ? RangeTrend.of(readings: readings, smallest: metric.info.minimumSpan * Slow.smallestShare) : nil
    }

    /// The small line alone: every day of the last weeks, or only the readings of values that are measured now and then.
    public static func line(_ metric: MetricID, series: MetricSeries, on day: DayKey, days: Int = 28) -> [Double?] {
        guard metric.info.isMeasuredNowAndThen else { return series.values(from: day - (days - 1), to: day) }
        return series.readings(until: day).suffix(lineReadings).map(\.value)
    }

    /// Points of the small line for values that are measured now and then: about half a year of a weekly weight.
    private static let lineReadings = 24
}

public extension MetricGlance {
    /// Next to a number that still moves today: "Usually 10,388 in a whole day", "Usually 18% in the evening". Otherwise noon would look
    /// like a bad day. The first place for a second line is between the number and the rest. In a narrow tile "day" may still go below.
    var usualTextOfWholeDay: String? {
        guard let usual = usualText else { return nil }
        let rest = metric == .energy ? tr("in\u{00A0}the evening", "am\u{00A0}Abend") : tr("in\u{00A0}a\u{00A0}whole day", "am\u{00A0}ganzen Tag")
        return usual.replacingOccurrences(of: " ", with: "\u{00A0}") + " " + rest
    }

    /// Only the number, for places where a sign says "usual": "58 ms", for a day that still goes on "10,388 / day" and "18% evenings".
    func usualValue(isRunning: Bool) -> String? {
        guard usualText != nil, let baseline else { return nil }
        let value = metric.text(baseline)
        // Only what grows or shrinks through the day. A score or a mean has no "per day".
        guard isRunning, [.energy, .strain, .netEnergy].contains(metric) || metric.info.daily == .sum else { return value }
        return value + (metric == .energy ? tr("\u{00A0}evenings", "\u{00A0}abends") : tr("\u{00A0}/\u{00A0}day", "\u{00A0}/\u{00A0}Tag"))
    }

    /// `isRunning`: the day still goes on, so a sum of today stands next to whole days.
    func usualText(isRunning: Bool) -> String? { isRunning && metric.info.movesAllDay ? usualTextOfWholeDay : usualText }
}
