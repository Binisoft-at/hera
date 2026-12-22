import Foundation
import HeraBase

/// The stretch of time a day's Stress and Energy cover: from the start of the night that ends on the day to the start
/// of the next night.
public struct DayWindow: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    /// The day isn't over: `end` is now.
    public var isRunning: Bool

    public init(start: Date, end: Date, isRunning: Bool = false) {
        self.start = start
        self.end = max(start, end)
        self.isRunning = isRunning
    }

    /// Windows of neighbouring days touch and never overlap, so no quarter hour counts twice.
    /// - Parameters:
    ///   - sleepStart: start of the main sleep that ends on `day`; nil when none was recorded (the day then starts at midnight).
    ///   - nextSleepStart: start of the main sleep that ends on the next day, once it is known.
    ///   - nextTimeZone: where the next day begins, when that is another time zone.
    public init(day: DayKey, sleepStart: Date?, nextSleepStart: Date?, now: Date, timeZone: TimeZone, nextTimeZone: TimeZone? = nil) {
        let start = Self.border(day, sleepStart, timeZone), end = Self.border(day + 1, nextSleepStart, nextTimeZone ?? timeZone)
        self.init(start: start, end: min(end, TimeGrid.quarter(now, .up)), isRunning: nextSleepStart == nil && now < end)
    }

    /// A night can start from noon to noon around its midnight; anything else is cut there.
    private static func border(_ day: DayKey, _ sleepStart: Date?, _ timeZone: TimeZone) -> Date {
        let midnight = day.start(in: timeZone)
        guard let sleepStart else { return midnight }
        let earliest = ClockTime(minutes: 720).date(on: day - 1, timeZone: timeZone)
        let latest = ClockTime(minutes: 720).date(on: day, timeZone: timeZone)
        return TimeGrid.quarter(min(max(sleepStart, earliest), latest))
    }
}

/// One day of Apple Health data with the minutes that belong to Stress.
public struct StressSource: Sendable {
    public var health: HealthDay
    /// Per minute of the day, from the Strain engine: true = belongs to Stress, false = counts for Strain (workout,
    /// moving, or a high heart rate). Both engines read the same mask, so no minute feeds both scores. Minutes the
    /// mask doesn't reach count as rest.
    public var restMask: [Bool]
    /// Workouts from start to end that Apple Health may not know, also from the Strain engine: George's sessions.
    public var training: [DateInterval]

    public init(health: HealthDay, restMask: [Bool], training: [DateInterval] = []) {
        self.health = health
        self.restMask = restMask
        self.training = training
    }
}

/// Fifteen minutes of a day.
public struct StressBin: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case asleep, still
        /// Shown as a gap labelled "Active", never as stress.
        case activity
        case noData

        public var title: String {
            switch self {
            case .asleep: tr("Asleep", "Schlaf")
            case .still: tr("At rest", "In Ruhe")
            case .activity: tr("Active", "Aktiv")
            case .noData: tr("Not measured", "Nicht gemessen")
            }
        }
    }

    public var start: Date
    public var kind: Kind
    /// Median of the usable minutes, bpm.
    public var heartRate: Double?
    /// ms, of the day's HRV kind.
    public var hrv: Double?
    public var mindfulMinutes: Double
    /// 0…100; nil when active, not measured, or without a personal reference yet.
    public var value: Double?

    public var id: Date { start }
    public var end: Date { start.addingTimeInterval(TimeGrid.binSeconds) }

    public init(start: Date, kind: Kind, heartRate: Double? = nil, hrv: Double? = nil, mindfulMinutes: Double = 0,
                value: Double? = nil) {
        self.start = start
        self.kind = kind
        self.heartRate = heartRate
        self.hrv = hrv
        self.mindfulMinutes = mindfulMinutes
        self.value = value
    }
}

public struct StressPoint: Codable, Equatable, Sendable {
    /// Start of the quarter hour.
    public var date: Date
    public var value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// Usual heart rate and HRV of a day while awake and still. The personal reference is built from these.
public struct StillStats: Codable, Equatable, Sendable {
    public struct HRV: Codable, Equatable, Sendable {
        public var kind: HRVKind
        public var bins: Int
        /// ln(ms).
        public var median: Double
        public var spread: Double

        public init(kind: HRVKind, bins: Int, median: Double, spread: Double) {
            self.kind = kind
            self.bins = bins
            self.median = median
            self.spread = spread
        }
    }

    public var bins: Int
    public var heartRate: Double
    /// 1.4826 · median absolute deviation, bpm.
    public var heartRateSpread: Double
    public var hrv: [HRV]

    public init(bins: Int, heartRate: Double, heartRateSpread: Double, hrv: [HRV] = []) {
        self.bins = bins
        self.heartRate = heartRate
        self.heartRateSpread = heartRateSpread
        self.hrv = hrv
    }
}

/// How this person's heart usually behaves when awake and still. Sleep is measured on the same scale, so a normal
/// night reads low and a restless one clearly higher.
public struct StressReference: Codable, Equatable, Sendable {
    public var days: Int
    public var heartRate: Double
    public var heartRateSD: Double
    public var hrvKind: HRVKind?
    public var hrvDays: Int
    /// ln(ms); nil until three days with HRV.
    public var hrv: Double?
    public var hrvSD: Double?

    public init(days: Int, heartRate: Double, heartRateSD: Double, hrvKind: HRVKind? = nil, hrvDays: Int = 0,
                hrv: Double? = nil, hrvSD: Double? = nil) {
        self.days = days
        self.heartRate = heartRate
        self.heartRateSD = heartRateSD
        self.hrvKind = hrvKind
        self.hrvDays = hrvDays
        self.hrv = hrv
        self.hrvSD = hrvSD
    }
}

/// How Stress differed between the half hours before and after a mindful session.
public struct MindfulEffect: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    /// After minus before, in points.
    public var change: Double

    public init(start: Date, end: Date, change: Double) {
        self.start = start
        self.end = end
        self.change = change
    }
}

/// The reasons behind the Stress of a day. The raw value is the `ScoreDriver.id`.
public enum StressDriver: String, Codable, CaseIterable, Sendable {
    case sleep, heartRate, hrv
}

/// Why a day has no Stress number yet.
public enum StressGap: String, Codable, CaseIterable, Sendable {
    case noHeartRate, noReference, fewQuietBins, fewSleepBins

    public var text: String {
        switch self {
        case .noHeartRate: tr("No heart rate recorded.", "Kein Puls aufgezeichnet.")
        case .noReference:
            tr("Hera needs three days with your watch to know your usual heart rate at rest.",
               "Hera braucht drei Tage mit deiner Uhr, um deinen üblichen Puls in Ruhe zu kennen.")
        case .fewQuietBins:
            tr("Shown after about two quiet hours with your watch on.",
               "Kommt nach etwa zwei ruhigen Stunden mit Uhr am Handgelenk.")
        case .fewSleepBins:
            tr("The day's number needs a night with your watch on.",
               "Der Tageswert braucht eine Nacht mit Uhr am Handgelenk.")
        }
    }
}

/// Stress of one day: how activated the body was while the person wasn't moving. Not a statement about feelings:
/// coffee, heat, digestion, talking and joy move heart rate as well.
public struct StressDay: Codable, Equatable, Sendable {
    public var day: DayKey
    public var window: DayWindow
    /// Every quarter hour of the window, without gaps.
    public var bins: [StressBin]
    /// Mean of all quarter hours asleep or at rest. Drivers add up to the distance from 25, sitting quietly.
    public var score: ScoreResult
    /// "Daytime stress": mean while awake and still.
    public var daytimeStress: Double?
    public var sleepStress: Double?
    public var highest: StressPoint?
    public var lowest: StressPoint?
    /// The latest measured quarter hour ("Now" while the day is running).
    public var latest: StressPoint?
    /// Awake and still only.
    public var lowMinutes: Int
    public var mediumMinutes: Int
    public var highMinutes: Int
    /// "Measured x h of y h", without active time.
    public var measuredMinutes: Int
    public var possibleMinutes: Int
    /// Share of the awake, not active time that was measured, 0…1.
    public var coverage: Double
    public var mindfulMinutes: Double
    public var mindfulEffects: [MindfulEffect]
    /// This day's share in future references; nil with fewer than eight quiet quarter hours.
    public var still: StillStats?
    /// What this day was compared with.
    public var reference: StressReference?
    public var referenceDays: Int
    /// Set when there is no number for the day.
    public var gap: StressGap?

    public init(day: DayKey, window: DayWindow, bins: [StressBin] = [], score: ScoreResult, daytimeStress: Double? = nil,
                sleepStress: Double? = nil, highest: StressPoint? = nil, lowest: StressPoint? = nil, latest: StressPoint? = nil,
                lowMinutes: Int = 0, mediumMinutes: Int = 0, highMinutes: Int = 0, measuredMinutes: Int = 0,
                possibleMinutes: Int = 0, coverage: Double = 0, mindfulMinutes: Double = 0, mindfulEffects: [MindfulEffect] = [],
                still: StillStats? = nil, reference: StressReference? = nil, referenceDays: Int = 0, gap: StressGap? = nil) {
        self.day = day
        self.window = window
        self.bins = bins
        self.score = score
        self.daytimeStress = daytimeStress
        self.sleepStress = sleepStress
        self.highest = highest
        self.lowest = lowest
        self.latest = latest
        self.lowMinutes = lowMinutes
        self.mediumMinutes = mediumMinutes
        self.highMinutes = highMinutes
        self.measuredMinutes = measuredMinutes
        self.possibleMinutes = possibleMinutes
        self.coverage = coverage
        self.mindfulMinutes = mindfulMinutes
        self.mindfulEffects = mindfulEffects
        self.still = still
        self.reference = reference
        self.referenceDays = referenceDays
        self.gap = gap
    }

    /// The day's average is the score itself, so the card can't show two different numbers.
    public var average: Double? { score.value }
    public var isPartlyMeasured: Bool { score.value != nil && coverage < ReadinessConstants.Stress.minimumCoverage }
    public var band: LevelBand? { score.value.map(LevelBand.init) }

    /// The line of the chart: the median of three neighbours, which takes out single spikes. One entry per bin,
    /// nil where the line breaks. All day values use the bins themselves.
    public var line: [Double?] {
        bins.indices.map { index in
            guard bins[index].value != nil else { return nil }
            return Stats.median(bins[max(0, index - 1)...min(bins.count - 1, index + 1)].compactMap(\.value))
        }
    }
}
