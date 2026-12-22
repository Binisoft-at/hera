import Foundation
import HeraBase

/// A number the journal is compared with, and the smallest difference that would matter in daily life. Differences below it
/// are never shown as a link, however clear the statistics are.
public struct JournalOutcome: Sendable {
    public enum Moment: Sendable {
        /// The night after the journal day; known in the morning.
        case night
        /// The morning after.
        case morning
        /// The whole next day; only complete when that day is over.
        case nextDay
    }

    public let metric: MetricID
    /// In the unit of the difference: points, bpm, minutes or %.
    public let minimumDifference: Double
    /// Compared on the logarithm and shown in %, because the metric varies in proportion to its size.
    public let isRelative: Bool
    public let moment: Moment

    /// The first six are spec 05, section 11.1. The others use the same thinking: about the size of an ordinary night-to-night
    /// change (design choices); breathing rate: the within-person spread of 0.5.
    public static let all: [JournalOutcome] = [
        JournalOutcome(metric: .recovery, minimumDifference: 3, isRelative: false, moment: .morning),
        JournalOutcome(metric: .sleepScore, minimumDifference: 3, isRelative: false, moment: .night),
        JournalOutcome(metric: .hrv, minimumDifference: 3, isRelative: true, moment: .night),
        JournalOutcome(metric: .sleepingHeartRate, minimumDifference: 1, isRelative: false, moment: .night),
        JournalOutcome(metric: .timeAsleep, minimumDifference: 15, isRelative: false, moment: .night),
        JournalOutcome(metric: .stress, minimumDifference: 3, isRelative: false, moment: .nextDay),
        JournalOutcome(metric: .restingHeartRate, minimumDifference: 1, isRelative: false, moment: .nextDay),
        JournalOutcome(metric: .energy, minimumDifference: 3, isRelative: false, moment: .nextDay),
        JournalOutcome(metric: .mood, minimumDifference: 0.5, isRelative: false, moment: .nextDay),
        JournalOutcome(metric: .sleepLatency, minimumDifference: 5, isRelative: false, moment: .night),
        JournalOutcome(metric: .awakeMinutes, minimumDifference: 10, isRelative: false, moment: .night),
        JournalOutcome(metric: .deepMinutes, minimumDifference: 10, isRelative: false, moment: .night),
        JournalOutcome(metric: .remMinutes, minimumDifference: 10, isRelative: false, moment: .night),
        JournalOutcome(metric: .respiratoryRate, minimumDifference: 0.5, isRelative: false, moment: .night),
    ]

    /// Tested in every run. Few on purpose: every further number adds chance findings. Heart rate is the one measured asleep,
    /// because Apple changes the resting heart rate during the day (spec 04, 2.1).
    public static let standard: [MetricID] = [.recovery, .sleepScore, .hrv, .sleepingHeartRate, .timeAsleep, .stress]

    /// nil for metrics Hera doesn't compare with the journal.
    public static func of(_ metric: MetricID) -> JournalOutcome? { byMetric[metric] }

    private static let byMetric = Dictionary(all.map { ($0.metric, $0) }, uniquingKeysWith: { first, _ in first })

    /// The value as it enters the calculation. nil for broken values; the limit only keeps nonsense from overflowing.
    func working(_ value: Double?) -> Double? {
        guard let value, value.isFinite, abs(value) < 1e9 else { return nil }
        guard isRelative else { return value }
        return value > 0 ? log(value) : nil
    }

    /// A difference of working values as people see it.
    func shown(_ difference: Double) -> Double { isRelative ? (exp(difference) - 1) * 100 : difference }

    /// True when a higher value is the better one, false when lower is, nil when it depends.
    public var higherIsBetter: Bool? {
        switch metric.info.direction {
        case .higherIsBetter: true
        case .lowerIsBetter: false
        case .neutral: nil
        }
    }

    /// "the next morning"
    var momentText: String {
        switch moment {
        case .night: tr("in the night after", "in der Nacht danach")
        case .morning: tr("the next morning", "am nächsten Morgen")
        case .nextDay: tr("the next day", "am nächsten Tag")
        }
    }
}
