import Foundation
import HeraBase

/// Where a value lies in the person's own usual range. A word, never a verdict.
public enum RangeStatus: String, Codable, CaseIterable, Sendable {
    /// Nothing measured on that day.
    case noData
    /// Fewer than seven days to compare with.
    case calibrating
    case lower, normal, higher

    public var title: String {
        switch self {
        case .noData: tr("No data", "Keine Daten")
        case .calibrating: tr("Calibrating", "Lernt noch")
        case .lower: tr("Lower", "Niedriger")
        case .normal: tr("Normal", "Normal")
        case .higher: tr("Higher", "Höher")
        }
    }

    public var symbol: String {
        switch self {
        case .noData: "minus"
        case .calibrating: "hourglass"
        case .lower: "arrow.down"
        case .normal: "checkmark"
        case .higher: "arrow.up"
        }
    }

    public var isOutside: Bool { self == .lower || self == .higher }

    /// The word for a metric: times of the day are earlier or later, everything else is lower or higher.
    public func title(for metric: MetricID) -> String {
        guard case .clock = metric.info.format else { return title }
        switch self {
        case .lower: return tr("Earlier", "Früher")
        case .higher: return tr("Later", "Später")
        case .noData, .calibrating, .normal: return title
        }
    }

    public func tone(for metric: MetricID) -> RangeTone {
        switch self {
        case .noData, .calibrating: return .quiet
        case .normal: return .usual
        case .lower, .higher:
            let isHigher = self == .higher
            switch metric {
            // Going to bed earlier or later is a different day, not a better one.
            case .bedtime, .wakeTime: return .quiet
            // A cool wrist comes from a cool room, and falling asleep at once can mean that sleep is missing.
            case .wristTemperature, .sleepLatency: return isHigher ? .watch : .quiet
            case .hrv, .oxygen, .timeAsleep, .deepMinutes, .remMinutes: return isHigher ? .favourable : .watch
            default: return isHigher == (metric.info.direction == .higherIsBetter) ? .favourable : .watch
            }
        }
    }
}

/// The colour role of a status. There is no red: a single day is never an alarm.
public enum RangeTone: String, Codable, CaseIterable, Sendable {
    /// Gray: nothing to say yet, or neither better nor worse.
    case quiet
    /// Green.
    case usual
    /// Blue: outside, in the direction linked with good rest.
    case favourable
    /// Amber: outside, in the other direction.
    case watch

    /// What the colour says, for VoiceOver. nil where the word next to it says everything.
    public var title: String? {
        switch self {
        case .quiet, .usual: nil
        case .favourable: tr("favourable", "günstig")
        case .watch: tr("worth a look", "einen Blick wert")
        }
    }
}

/// Direction of the last seven days against the usual value.
public enum RangeTrend: String, Codable, CaseIterable, Sendable {
    case falling, stable, rising

    public var title: String {
        switch self {
        case .falling: tr("Falling this week", "Sinkt diese Woche")
        case .stable: tr("Stable this week", "Stabil diese Woche")
        case .rising: tr("Rising this week", "Steigt diese Woche")
        }
    }

    /// The same word lab values use.
    public var word: String {
        switch self {
        case .falling: tr("Falling", "Fallend")
        case .stable: tr("Stable", "Stabil")
        case .rising: tr("Rising", "Steigend")
        }
    }

    public var symbol: String {
        switch self {
        case .falling: "arrow.down.right"
        case .stable: "arrow.right"
        case .rising: "arrow.up.right"
        }
    }
}

/// The person's usual range of one daily value: median ± 1.5 personal SDs of the last 60 days.
public struct UsualRange: Codable, Equatable, Sendable {
    /// In the metric's unit; nil when the day has none.
    public var value: Double?
    /// Days behind the range.
    public var days: Int
    /// Set as soon as there is one day.
    public var median: Double?
    /// Ends of the usual range, from seven days on.
    public var low: Double?
    public var high: Double?
    public var status: RangeStatus
    public var trend: RangeTrend?
    /// 0 = bottom, 1 = top; the usual range is exactly the middle third.
    public var rail: Double?

    /// Compares `value` with the days before it. `week` holds the last seven days, the day itself included.
    /// - Parameters:
    ///   - priorSD: typical spread that steadies the range while there are few days; nil to use only the person's own.
    ///   - usesLogarithm: compare on the ln scale (HRV). `priorSD` is then in ln units; all results are in the normal unit.
    ///   - lowerLimit and upperLimit: ends of what can exist, for example 0 minutes and 100 %.
    public init(value: Double?, history: [Double], week: [Double] = [], priorSD: Double?, usesLogarithm: Bool = false,
                lowerLimit: Double? = nil, upperLimit: Double? = nil) {
        typealias C = ReadinessConstants.UsualRange
        func inward(_ x: Double) -> Double? {
            guard x.isFinite else { return nil }
            return usesLogarithm ? (x > 0 ? log(x) : nil) : x
        }
        func outward(_ x: Double) -> Double { usesLogarithm ? exp(x) : x }
        let today = value.flatMap(inward)
        self.value = today == nil ? nil : value
        status = today == nil ? .noData : .calibrating
        days = 0
        guard let baseline = PersonalBaseline(values: history.compactMap(inward), priorSD: priorSD) else { return }
        days = baseline.count
        median = outward(baseline.median)
        let half = C.width * baseline.sdPredictive
        guard baseline.count >= C.minimumDays, half > 0 else { return }
        low = max(outward(baseline.median - half), lowerLimit ?? -.infinity)
        high = min(outward(baseline.median + half), upperLimit ?? .infinity)
        if let shift = baseline.weekZ(week.compactMap(inward)) {
            // `weekZ` counts in half SDs, the trend rule in whole ones.
            let sds = shift * ReadinessConstants.Baseline.weekUnit
            trend = sds > C.trend ? .rising : sds < -C.trend ? .falling : .stable
        }
        guard let today else { return }
        status = today < baseline.median - half ? .lower : today > baseline.median + half ? .higher : .normal
        rail = Self.rail(today, median: baseline.median, sdPredictive: baseline.sdPredictive)
    }

    /// Usual range of a metric on a day. `series` holds one value per day in the metric's unit; HRV in ms, all of one kind.
    /// nil for metrics that have no usual range (steps, energy, daylight …).
    public static func of(_ metric: MetricID, on day: DayKey, series: [DayKey: Double], hrvKind: HRVKind = .sdnn) -> UsualRange? {
        of(metric, on: day, hrvKind: hrvKind) { series[$0] }
    }

    public static func of(_ metric: MetricID, on day: DayKey, hrvKind: HRVKind, value: (DayKey) -> Double?) -> UsualRange? {
        guard metric.info.hasUsualRange else { return nil }
        let limits = limits(of: metric)
        let past = DayKey.range(day - ReadinessConstants.Baseline.windowDays, day - 1).compactMap(value)
        let week = day.lastDays(ReadinessConstants.Baseline.weekDays).compactMap(value)
        return UsualRange(value: value(day), history: past, week: week, priorSD: priorSD(metric, hrvKind: hrvKind),
                          usesLogarithm: metric == .hrv, lowerLimit: limits.low, upperLimit: limits.high)
    }

    /// What can exist at all: no minutes below zero, no oxygen above 100 %. nil where nothing has to stop a range.
    public static func limits(of metric: MetricID) -> (low: Double?, high: Double?) {
        if case .duration = metric.info.format { return (0, nil) }
        return (nil, metric == .oxygen ? 100 : nil)
    }

    static func priorSD(_ metric: MetricID, hrvKind: HRVKind) -> Double? {
        typealias SD = ReadinessConstants.PriorSD
        switch metric {
        case .hrv: return SD.hrv(hrvKind)
        case .sleepingHeartRate, .restingHeartRate: return SD.sleepingHeartRate
        case .daytimeHeartRate, .walkingHeartRate: return SD.daytimeHeartRate
        case .respiratoryRate: return SD.respiratoryRate
        case .wristTemperature: return SD.wristTemperature
        case .oxygen: return SD.oxygen
        case .timeAsleep: return SD.timeAsleep
        case .deepMinutes: return SD.deepSleep
        case .remMinutes: return SD.remSleep
        case .sleepLatency: return SD.sleepLatency
        case .bedtime, .wakeTime: return SD.sleepTimes
        default: return nil
        }
    }

    /// Position on the vertical rail. HRV goes in as ln(ms). nil when there is no spread to compare with.
    public static func rail(_ value: Double, median: Double, sdPredictive: Double) -> Double? {
        guard value.isFinite, median.isFinite, sdPredictive.isFinite, sdPredictive > 0 else { return nil }
        let halves = (value - median) / (ReadinessConstants.UsualRange.width * sdPredictive)
        return Stats.clamp(0.5 + halves / 6, 0, 1)
    }

    /// Difference from the median, for values whose absolute number says little (wrist temperature).
    public var difference: Double? {
        guard let value, let median else { return nil }
        return value - median
    }

    public func tone(_ metric: MetricID) -> RangeTone { status.tone(for: metric) }

    /// How much HRV moved within a week: 100 · SD / mean of ln(ms). For information only; a low value matters only
    /// when HRV is also low (Altini).
    public static func hrvStability(_ week: [Double]) -> Double? {
        let values = week.filter { $0.isFinite && $0 > 0 }.map { log($0) }
        guard values.count >= ReadinessConstants.Baseline.weekMinimum, let mean = Stats.mean(values), mean > 0,
              let sd = Stats.sd(values) else { return nil }
        return 100 * sd / mean
    }
}

/// The six tiles of the Health Monitor.
public enum HealthMonitor {
    public static let metrics: [MetricID] = [.respiratoryRate, .sleepingHeartRate, .hrv, .oxygen, .wristTemperature, .timeAsleep]

    public struct Tile: Codable, Equatable, Sendable, Identifiable {
        public var metric: MetricID
        public var range: UsualRange
        public var id: MetricID { metric }

        public init(metric: MetricID, range: UsualRange) {
            self.metric = metric
            self.range = range
        }
    }

    /// The tiles of a day. `timeAsleep` is the series of the Sleep engine in minutes.
    public static func tiles(on day: DayKey, nights: [DayKey: NightSignals], timeAsleep: [DayKey: Double]) -> [Tile] {
        let kind = RecoveryEngine.hrvKind(for: day, nights: nights)
        return metrics.compactMap { metric in
            let range = UsualRange.of(metric, on: day, hrvKind: kind ?? .sdnn) { past in
                metric == .timeAsleep ? timeAsleep[past] : nights[past].flatMap { SignalMetrics.value(metric, night: $0, hrvKind: kind) }
            }
            return range.map { Tile(metric: metric, range: $0) }
        }
    }

    /// One sentence above the grid.
    public static func summary(_ tiles: [Tile]) -> String {
        let compared = tiles.filter { [.lower, .normal, .higher].contains($0.range.status) }
        let outside = compared.filter(\.range.status.isOutside).count
        if compared.isEmpty {
            return tiles.contains { $0.range.status == .calibrating }
                ? tr("Hera is still learning what is usual for you.", "Hera lernt noch, was für dich üblich ist.")
                : tr("Nothing measured last night.", "Letzte Nacht wurde nichts gemessen.")
        }
        if outside == 0 {
            return compared.count == 1
                ? tr("In your usual range.", "In deinem üblichen Bereich.")
                : tr("All \(compared.count) in your usual range.", "Alle \(compared.count) in deinem üblichen Bereich.")
        }
        return outside == 1
            ? tr("1 of \(compared.count) outside your usual range.", "1 von \(compared.count) außerhalb deines üblichen Bereichs.")
            : tr("\(outside) of \(compared.count) outside your usual range.",
                 "\(outside) von \(compared.count) außerhalb deines üblichen Bereichs.")
    }
}
