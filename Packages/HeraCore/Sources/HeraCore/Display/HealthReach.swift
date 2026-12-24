import Foundation
import HeraBase

/// What this person's devices record, from the last 28 days. Decides words only, never a calculation.
public struct HealthReach: Equatable, Sendable {
    public var hasPulse: Bool
    public var hasNightPulse: Bool
    public var hasSleep: Bool
    public var hasSteps: Bool

    public init(series: [MetricID: MetricSeries], today: DayKey) {
        func has(_ metrics: MetricID...) -> Bool { metrics.contains { series[$0]?.latest(on: today, within: 28) != nil } }
        hasPulse = has(.daytimeHeartRate, .sleepingHeartRate)
        hasNightPulse = has(.hrv, .sleepingHeartRate)
        hasSleep = has(.timeAsleep)
        hasSteps = has(.steps)
    }

    /// An iPhone alone.
    public var isPhoneOnly: Bool { hasSteps && !hasPulse }

    /// What to say instead of "No data". nil = the word as today.
    public func word(_ kind: ScoreKind, state: ScoreState) -> String? { nil }
}
