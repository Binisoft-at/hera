import Foundation
import HeraBase

/// Where the muscle points of a workout come from.
public enum SetsSource: String, Codable, Sendable {
    /// Every set with weight, repetitions and effort.
    case logged
    /// Only the number of sets is known.
    case count
    /// Nothing but the duration.
    case duration
}

/// One workout's share of the day, or everything outside workouts.
public struct StrainPart: Codable, Equatable, Identifiable, Sendable {
    /// The workout (or George's session, when Health doesn't know it). nil = everyday life.
    public var workoutID: UUID?
    public var kind: ActivityKind?
    /// George's session behind the workout.
    public var sessionID: UUID?
    public var cardioPoints: Double
    public var muscularPoints: Double
    /// Strain points out of the day's total: "52 of 63". All shares add up to the score.
    public var share: Double
    /// Minutes in zone 0…5, only those with a heart rate.
    public var zoneMinutes: [Double]
    /// Minutes of the workout on this day, without pauses.
    public var minutes: Double
    /// Share of the minutes with a heart rate, 0…1. nil for everyday life.
    public var heartRateCoverage: Double?
    public var setsSource: SetsSource?
    /// More than a fifth of the points is estimated instead of measured.
    public var isEstimated: Bool

    public init(workoutID: UUID? = nil, kind: ActivityKind? = nil, sessionID: UUID? = nil, cardioPoints: Double = 0,
                muscularPoints: Double = 0, share: Double = 0, zoneMinutes: [Double] = Array(repeating: 0, count: 6),
                minutes: Double = 0, heartRateCoverage: Double? = nil, setsSource: SetsSource? = nil, isEstimated: Bool = false) {
        self.workoutID = workoutID
        self.kind = kind
        self.sessionID = sessionID
        self.cardioPoints = cardioPoints
        self.muscularPoints = muscularPoints
        self.share = share
        self.zoneMinutes = zoneMinutes
        self.minutes = minutes
        self.heartRateCoverage = heartRateCoverage
        self.setsSource = setsSource
        self.isEstimated = isEstimated
    }

    public var isEveryday: Bool { workoutID == nil }
    public var points: Double { cardioPoints + muscularPoints }
    /// Also the id of its driver in the score.
    public var id: String {
        guard let workoutID else { return StrainEngine.everydayID }
        return "workout:\((kind ?? .other).rawValue):\(workoutID.uuidString)"
    }
}

/// The result of one day. Codes and numbers only, safe to store.
public struct StrainDay: Codable, Equatable, Sendable {
    public var day: DayKey
    public var score: ScoreResult
    public var cardioPoints: Double
    public var muscularPoints: Double
    /// Muscle points of other sports. They count for Muscular Load only, because the pulse already counts them in Strain.
    public var sportPoints: Double
    /// Workouts by start, everyday life last.
    public var parts: [StrainPart]
    /// Minutes in zone 0…5. Zone 0 counts only inside workouts, otherwise it would show the whole day.
    public var zoneMinutes: [Double]
    /// Strain at the end of every 15-minute step since midnight. Never falls. Today it ends with the current step.
    public var curve: [Double]
    /// Minutes with a heart rate, short gaps filled.
    public var heartRateMinutes: Int
    /// Mean heart rate while awake and outside workouts.
    public var daytimeHeartRate: Double?
    /// All workouts without pauses, each minute once.
    public var workoutMinutes: Double
    public var strengthMinutes: Double
    /// Minutes in other workouts from 40 % of the heart rate reserve on.
    public var cardioMinutes: Double
    /// Completed sets without warm-ups and stretching. nil when nobody counted them.
    public var hardSets: Double?
    public var liftedVolume: Double?
    /// Enough was recorded to know the day. A day with the watch in the drawer isn't a rest day.
    public var isKnown: Bool
    /// The same for muscle points, where George's log tells.
    public var isMuscularKnown: Bool
    /// The watch may deliver late data for two days; after that the day stays as it is.
    public var isFinal: Bool
    /// What the day was measured with.
    public var anchors: HeartAnchors

    public init(day: DayKey, score: ScoreResult, cardioPoints: Double = 0, muscularPoints: Double = 0, sportPoints: Double = 0,
                parts: [StrainPart] = [], zoneMinutes: [Double] = Array(repeating: 0, count: 6), curve: [Double] = [],
                heartRateMinutes: Int = 0, daytimeHeartRate: Double? = nil, workoutMinutes: Double = 0,
                strengthMinutes: Double = 0, cardioMinutes: Double = 0, hardSets: Double? = nil, liftedVolume: Double? = nil,
                isKnown: Bool = false, isMuscularKnown: Bool = false, isFinal: Bool = false, anchors: HeartAnchors) {
        self.day = day
        self.score = score
        self.cardioPoints = cardioPoints
        self.muscularPoints = muscularPoints
        self.sportPoints = sportPoints
        self.parts = parts
        self.zoneMinutes = zoneMinutes
        self.curve = curve
        self.heartRateMinutes = heartRateMinutes
        self.daytimeHeartRate = daytimeHeartRate
        self.workoutMinutes = workoutMinutes
        self.strengthMinutes = strengthMinutes
        self.cardioMinutes = cardioMinutes
        self.hardSets = hardSets
        self.liftedVolume = liftedVolume
        self.isKnown = isKnown
        self.isMuscularKnown = isMuscularKnown
        self.isFinal = isFinal
        self.anchors = anchors
    }

    /// Load points of the day; nil when the day is unknown. This is the series for `TargetEngine`.
    public var loadPoints: Double? { isKnown ? cardioPoints + muscularPoints : nil }
    /// The series for Cardio Load.
    public var cardioLoadPoints: Double? { isKnown ? cardioPoints : nil }
    /// The series for Muscular Load.
    public var muscularLoadPoints: Double? { isMuscularKnown ? muscularPoints + sportPoints : nil }

    /// Everything this day adds to the metric history. Unknown values are left out. The loads come from `LoadEngine`.
    public func metrics(cardioLoad: LoadSummary? = nil, muscularLoad: LoadSummary? = nil) -> [MetricID: Double] {
        var result: [MetricID: Double] = [:]
        result[.cardioLoad] = cardioLoad?.week
        result[.muscularLoad] = muscularLoad?.week
        result[.hardSets] = hardSets
        result[.liftedVolume] = liftedVolume
        guard score.value != nil else { return result }
        result[.strain] = score.value
        result[.cardioPoints] = cardioPoints
        result[.muscularPoints] = muscularPoints
        result[.strengthMinutes] = strengthMinutes
        result[.cardioMinutes] = cardioMinutes
        result[.daytimeHeartRate] = daytimeHeartRate
        if heartRateMinutes > 0 {
            result[.zones23Minutes] = zoneMinutes[HeartZone.moderate.rawValue] + zoneMinutes[HeartZone.hardAerobic.rawValue]
            result[.zones45Minutes] = zoneMinutes[HeartZone.threshold.rawValue] + zoneMinutes[HeartZone.maximum.rawValue]
        }
        return result
    }
}

public extension Collection where Element == StrainDay {
    private func series(_ value: (StrainDay) -> Double?) -> [DayKey: Double] {
        var result: [DayKey: Double] = [:]
        for day in self { result[day.day] = value(day) }
        return result
    }

    /// Load points per known day, for `TargetEngine`.
    var loadSeries: [DayKey: Double] { series(\.loadPoints) }
    /// For `LoadEngine` with `.cardio`.
    var cardioSeries: [DayKey: Double] { series(\.cardioLoadPoints) }
    /// For `LoadEngine` with `.muscular`.
    var muscularSeries: [DayKey: Double] { series(\.muscularLoadPoints) }
    /// Zone minutes per day with a heart rate, for `CardioFocus` and `WeeklyActivity`.
    var zoneSeries: [DayKey: [Double]] {
        var result: [DayKey: [Double]] = [:]
        for day in self where day.heartRateMinutes > 0 { result[day.day] = day.zoneMinutes }
        return result
    }
}
