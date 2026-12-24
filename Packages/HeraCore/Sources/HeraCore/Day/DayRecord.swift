import Foundation
import HeraBase
import HeraJournal
import HeraLoad
import HeraReadiness
import HeraSleep

/// Every result of one day. Calculated once by `DayRun`; every screen, widget and answer of the buddy only reads it, so a
/// score can never have two values.
public struct DayRecord: Codable, Equatable, Identifiable, Sendable {
    public var day: DayKey
    public var timeZoneID: String
    public var mode: DayMode
    public var strain: StrainDay
    public var target: StrainTarget
    public var night: SleepNight?
    public var naps: [SleepNap]
    /// Only without a `night`: a source wrote the time in bed and no sleep.
    public var inBedOnly: SleepInBed?
    public var signals: NightSignals?
    public var recovery: RecoveryDay
    public var stress: StressDay
    public var energy: EnergyDay
    public var nutrition: NutritionDay
    public var cardioLoad: LoadSummary
    public var muscularLoad: LoadSummary
    /// Health Monitor, one tile per signal.
    public var tiles: [HealthMonitor.Tile]
    public var body: BodyUpdate
    public var fatigue: FatigueFlag?
    public var workouts: [WorkoutRecord]
    /// What the journal answers by itself for this day. The part about the night fills in the next morning.
    public var journal: [JournalReading]
    /// Caffeine doses in mg with time, for the curve on the page.
    public var caffeineDoses: [TimedSample]
    /// The day's value of every metric. Missing values are left out, never 0.
    public var values: [MetricID: Double]
    /// Tonight's sleep has begun and goes on, so there is no `night` yet and nothing is judged. nil in older records.
    public var isNightRunning: Bool?
    /// Training after midnight and before going to bed. It belongs to the next day, but Stress and Energy of this one go on until then.
    /// nil without one and in older records.
    public var lateWorkouts: [WorkoutRecord]?
    /// Meditation and breathing with their times, as they were recorded, cut to the window of Stress. nil in older records.
    public var mindful: [DateInterval]?

    public var id: DayKey { day }
    public var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }

    public func result(_ kind: ScoreKind) -> ScoreResult {
        switch kind {
        case .strain: strain.score
        case .recovery: recovery.score
        case .sleep: night?.score ?? .missing(.sleep, isNightRunning == true ? .nightRunning : .noSleep, engine: SleepEngine.version)
        case .stress: stress.score
        case .energy: energy.score
        case .nutrition: nutrition.score
        }
    }

    public subscript(metric: MetricID) -> Double? { values[metric] }

    /// Nothing at all was recorded.
    public var isEmpty: Bool { values.isEmpty && workouts.isEmpty && night == nil && inBedOnly == nil }
}

/// What later days need to know about a day. Small, so that a year of them loads quickly.
public struct DayMemory: Codable, Equatable, Sendable {
    public var day: DayKey
    public var signals: NightSignals?
    public var sleepScore: Double?
    public var timeAsleep: Double?
    /// Minutes around midnight, to notice a late night.
    public var fellAsleep: Double?
    public var recovery: Double?
    /// Load points; nil when the day is unknown.
    public var load: Double?
    public var cardio: Double?
    public var muscular: Double?
    public var strain: Double?
    public var restingHeartRate: Double?
    /// Heart rate and HRV in quiet quarter hours, the reference for Stress.
    public var still: StillStats?
    public var sleepStress: Double?
    public var energy: EnergyState?
    public var body: BodyEpisode?
    public var hasFatigueCard: Bool
    /// Cardio load ratio, only where the load engine judges it.
    public var loadRatio: Double?
    /// kcal burned, only for finished days.
    public var expenditure: Double?
    public var strengthSessions: Int
    public var workouts: [WorkoutRecord]
    /// Shift from UTC, to notice travel.
    public var utcOffset: Int
    /// Awake minutes with a heart rate. Ten hours make a day the watch was worn.
    public var wornMinutes: Int
    /// Minutes per heart rate zone without the time inside strength workouts, for Biological Age.
    public var cardioZones: [Double]
    /// Sleep regularity over four weeks and the pairs of days behind it.
    public var regularity: Double?
    public var regularityPairs: Int
    /// Automatic journal answers, for the patterns.
    public var journal: [JournalReading]
}

public extension DayRecord {
    /// Recovery stands still from noon on, the night can still be corrected. Then the page has two sleep scores and has to say why.
    var sleepScoreNote: String? {
        guard recovery.score.value != nil, let now = night?.score.value,
              let used = recovery.score.drivers.first(where: { $0.id == RecoveryDriver.sleep.rawValue && $0.isAvailable })?.value,
              used.rounded() != now.rounded() else { return nil }
        let before = MetricID.sleepScore.text(used)
        return tr("Your sleep score has changed since that morning. Recovery keeps counting with \(before), so it doesn't change afterwards.",
                  "Dein Schlafwert hat sich seit dem Morgen geändert. Die Erholung zählt weiter mit \(before), damit sie sich im Nachhinein nicht ändert.")
    }
}
