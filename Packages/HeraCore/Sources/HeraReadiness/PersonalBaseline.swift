import Foundation
import HeraBase

/// What is usual for this person: the median and how much the values vary from day to day.
///
/// Only the spread leans on a typical value while there are few nights. The middle never does: people differ by up to
/// 70 bpm in resting heart rate (Quer 2020), so an average of other people says little about one person.
public struct PersonalBaseline: Codable, Equatable, Sendable {
    /// Number of days behind it.
    public let count: Int
    public let median: Double
    /// Personal spread, mixed with the typical one.
    public let sd: Double
    /// `sd` plus the uncertainty of the median. This is what a new value is compared with.
    public let sdPredictive: Double

    /// nil without a single usable value. `priorSD` nil means: take the person's spread as it is.
    public init?(values: [Double], priorSD: Double? = nil) {
        typealias C = ReadinessConstants.Baseline
        let usable = values.filter(\.isFinite)
        guard let median = Stats.median(usable), let mad = Stats.mad(usable), median.isFinite else { return nil }
        let n = Double(usable.count)
        let raw = C.madFactor * mad
        let spread: Double
        if let priorSD {
            spread = ((C.priorNights * priorSD * priorSD + n * raw * raw) / (C.priorNights + n)).squareRoot()
        } else {
            spread = raw
        }
        guard spread.isFinite else { return nil }
        count = usable.count
        self.median = median
        sd = spread
        // Variance of a median for normally spread data: π / (2n).
        sdPredictive = spread * (1 + Double.pi / (2 * n)).squareRoot()
    }

    /// The baseline of a day: the values of the 60 days before it, the day itself excluded.
    public static func before(_ day: DayKey, priorSD: Double?, value: (DayKey) -> Double?) -> PersonalBaseline? {
        let days = DayKey.range(day - ReadinessConstants.Baseline.windowDays, day - 1)
        return PersonalBaseline(values: days.compactMap(value), priorSD: priorSD)
    }

    /// Distance from the usual value in personal SDs.
    public func z(_ value: Double) -> Double? {
        guard value.isFinite, sdPredictive > 0 else { return nil }
        return (value - median) / sdPredictive
    }

    /// Distance of the last seven days (today included) from the usual value, in half SDs. Needs three values.
    public func weekZ(_ week: [Double]) -> Double? {
        typealias C = ReadinessConstants.Baseline
        let usable = week.filter(\.isFinite)
        guard usable.count >= C.weekMinimum, sd > 0, let mean = Stats.mean(usable) else { return nil }
        return (mean - median) / (C.weekUnit * sd)
    }

    /// Last night and the week together; last night alone while the week is too thin.
    public func mixedZ(_ value: Double, week: [Double]) -> Double? {
        typealias C = ReadinessConstants.Baseline
        guard let night = z(value) else { return nil }
        guard let sevenDays = weekZ(week) else { return night }
        return C.nightShare * night + C.weekShare * sevenDays
    }

    public var isMature: Bool { count >= ReadinessConstants.Baseline.matureNights }
}

/// Low, medium or high: the bands of Recovery, Stress and Energy, decided on the number people see.
public enum LevelBand: String, Codable, CaseIterable, Sendable {
    case low, medium, high

    public init(_ score: Double) {
        let shown = score.isFinite ? score.rounded() : 0
        self = shown >= Double(ReadinessConstants.Bands.high) ? .high
            : shown >= Double(ReadinessConstants.Bands.medium) ? .medium : .low
    }

    public var title: String {
        switch self {
        case .low: tr("Low", "Niedrig")
        case .medium: tr("Medium", "Mittel")
        case .high: tr("High", "Hoch")
        }
    }
}
