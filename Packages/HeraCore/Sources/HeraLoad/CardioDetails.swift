import Foundation
import HeraBase

/// Minutes of activity as the World Health Organization counts them.
public struct WeeklyActivity: Codable, Equatable, Sendable {
    /// Zone 2.
    public var moderate: Double
    /// Zones 3 to 5.
    public var vigorous: Double

    /// One vigorous minute counts as two.
    public var equivalent: Double { moderate + 2 * vigorous }
    /// The WHO recommends at least 150 moderate minutes a week.
    public static let recommended = 150.0

    public init(moderate: Double, vigorous: Double) {
        self.moderate = moderate
        self.vigorous = vigorous
    }

    /// `zoneMinutes`: six values, zone 0 first.
    public init(zoneMinutes: [Double]) {
        let minutes = Self.clean(zoneMinutes)
        self.init(moderate: minutes[2], vigorous: minutes[3] + minutes[4] + minutes[5])
    }

    /// The seven days up to and including `day`. nil when none of them has a heart rate.
    public static func week(endingOn day: DayKey, zoneMinutes: [DayKey: [Double]]) -> WeeklyActivity? {
        sum(endingOn: day, days: 7, zoneMinutes: zoneMinutes).map(WeeklyActivity.init(zoneMinutes:))
    }

    static func sum(endingOn day: DayKey, days: Int, zoneMinutes: [DayKey: [Double]]) -> [Double]? {
        let known = day.lastDays(days).compactMap { zoneMinutes[$0] }
        guard !known.isEmpty else { return nil }
        return known.reduce(Array(repeating: 0, count: 6)) { sum, minutes in zip(sum, clean(minutes)).map(+) }
    }

    private static func clean(_ minutes: [Double]) -> [Double] {
        (0..<6).map { minutes.indices.contains($0) && minutes[$0].isFinite ? max(minutes[$0], 0) : 0 }
    }
}

/// How the cardio of the last four weeks is spread over easy, hard and very hard.
public struct CardioFocus: Codable, Equatable, Sendable {
    public enum Bucket: String, Codable, CaseIterable, Sendable {
        /// Zones 1 and 2.
        case lowAerobic
        /// Zones 3 and 4.
        case highAerobic
        /// Zone 5. The pulse lags behind, so short sprints are undercounted.
        case anaerobic

        /// Usual share in endurance training ("about 80 % easy"). A guide, not a rule.
        public var guide: ClosedRange<Double> {
            switch self {
            case .lowAerobic: 0.75...0.90
            case .highAerobic: 0.08...0.20
            case .anaerobic: 0.01...0.07
            }
        }
    }

    public var lowAerobicMinutes: Double
    public var highAerobicMinutes: Double
    public var anaerobicMinutes: Double

    public init(lowAerobicMinutes: Double, highAerobicMinutes: Double, anaerobicMinutes: Double) {
        self.lowAerobicMinutes = lowAerobicMinutes
        self.highAerobicMinutes = highAerobicMinutes
        self.anaerobicMinutes = anaerobicMinutes
    }

    static let days = 28
    static let minutesNeeded = 60.0

    /// nil with less than an hour of cardio in four weeks.
    public init?(endingOn day: DayKey, zoneMinutes: [DayKey: [Double]]) {
        guard let sum = WeeklyActivity.sum(endingOn: day, days: Self.days, zoneMinutes: zoneMinutes),
              sum[1...].reduce(0, +) >= Self.minutesNeeded else { return nil }
        self.init(lowAerobicMinutes: sum[1] + sum[2], highAerobicMinutes: sum[3] + sum[4], anaerobicMinutes: sum[5])
    }

    public func minutes(_ bucket: Bucket) -> Double {
        switch bucket {
        case .lowAerobic: lowAerobicMinutes
        case .highAerobic: highAerobicMinutes
        case .anaerobic: anaerobicMinutes
        }
    }

    /// 0…1.
    public func share(_ bucket: Bucket) -> Double {
        let total = lowAerobicMinutes + highAerobicMinutes + anaerobicMinutes
        return total > 0 ? minutes(bucket) / total : 0
    }

    /// Where most of the time went.
    public var main: Bucket { Bucket.allCases.reduce(.lowAerobic) { share($1) > share($0) ? $1 : $0 } }

    /// The bucket furthest below its guide, nil when none is.
    public var missing: Bucket? {
        let gaps = Bucket.allCases.map { (bucket: $0, gap: $0.guide.lowerBound - share($0)) }.filter { $0.gap > 0 }
        return gaps.max { $0.gap < $1.gap }?.bucket
    }
}

/// How fast the heart rate falls in the first minute after exercise.
public struct HeartRateRecovery: Codable, Equatable, Sendable {
    /// There is no accepted table by age and sources disagree, so these are plain words, no percentile and no alert.
    public enum Level: String, Codable, CaseIterable, Sendable {
        case low, fair, good, veryGood, excellent

        /// 12 is the cut-off of Cole 1999 with a walking cool-down, 18 a common benchmark; the rest is Hera's choice.
        public init(bpm: Double) {
            self = switch bpm {
            case ..<13: .low
            case ..<18: .fair
            case ..<25: .good
            case ..<40: .veryGood
            default: .excellent
            }
        }
    }

    /// Beats per minute, median of the last five readings.
    public var bpm: Double
    /// Change of the last 28 days against the 90 days before; nil when it is smaller than 3 bpm or there are too few readings.
    public var trend: Double?

    /// Judged by the whole number people see.
    public var level: Level { Level(bpm: bpm.rounded()) }

    public init(bpm: Double, trend: Double? = nil) {
        self.bpm = bpm
        self.trend = trend
    }

    static let recentDays = 28.0, comparedDays = 90.0
    static let smallestTrend = 3.0
    /// One reading means little.
    static let readingsForTrend = 3

    /// From the readings of the last 118 days. Older ones say nothing about today.
    public init?(readings: [TimedSample], now: Date) {
        let day = 86_400.0
        let clean = readings.filter { $0.value > 0 && $0.value < 150 && $0.start <= now }.sorted { $0.start < $1.start }
        let recentStart = now.addingTimeInterval(-Self.recentDays * day)
        let start = recentStart.addingTimeInterval(-Self.comparedDays * day)
        let usable = clean.filter { $0.start >= start }
        guard let bpm = Stats.median(usable.suffix(5).map(\.value)) else { return nil }
        let recent = usable.filter { $0.start >= recentStart }.map(\.value), before = usable.filter { $0.start < recentStart }.map(\.value)
        var trend: Double?
        if recent.count >= Self.readingsForTrend, before.count >= Self.readingsForTrend,
           let new = Stats.median(recent), let old = Stats.median(before), abs(new - old) >= Self.smallestTrend { trend = new - old }
        self.init(bpm: bpm, trend: trend)
    }

    /// The drop after a workout when Apple Health has no reading: the peak minus the mean of 50–70 s after the end.
    /// Only after real effort (70 % of the reserve) and with two samples in that window. `samples` reach past the end.
    public static func drop(after workout: WorkoutRecord, samples: [TimedSample], anchors: HeartAnchors) -> Double? {
        guard let peak = workout.peakHeartRate, peak <= HeartAnchorEngine.highestPlausible, anchors.reserve(peak) >= 0.70 else { return nil }
        let window = samples.filter {
            let seconds = $0.start.timeIntervalSince(workout.end)
            return seconds >= 50 && seconds <= 70 && $0.value >= 30 && $0.value <= 230
        }.map(\.value)
        guard window.count >= 2, let after = Stats.mean(window), after < peak else { return nil }
        return peak - after
    }
}

/// VO₂max compared with people of the same sex and age. Always an estimate of the watch.
public struct VO2MaxRating: Codable, Equatable, Sendable {
    public enum Level: String, Codable, CaseIterable, Sendable {
        case low, belowAverage, fair, good, excellent, superior

        public init(percentile: Double) {
            self = switch percentile {
            case ..<20: .low
            case ..<40: .belowAverage
            case ..<60: .fair
            case ..<80: .good
            case ..<95: .excellent
            default: .superior
            }
        }
    }

    /// 1…99: this share of people has a lower value.
    public var percentile: Double
    /// The table ends at 79; older people are compared with 70–79.
    public var isBeyondTable: Bool

    public var level: Level { Level(percentile: percentile) }

    public init(percentile: Double, isBeyondTable: Bool = false) {
        self.percentile = percentile
        self.isBeyondTable = isBeyondTable
    }

    private static let columns = [5.0, 10, 25, 50, 75, 90, 95]
    /// FRIEND registry, treadmill (Kaminsky 2015), ml/kg/min. One row per decade from 20–29 to 70–79.
    private static let men = [
        [29.0, 32.1, 40.1, 48.0, 55.2, 61.8, 66.3],
        [27.2, 30.2, 35.9, 42.4, 49.2, 56.5, 59.8],
        [24.2, 26.8, 31.9, 37.8, 45.0, 52.1, 55.6],
        [20.9, 22.8, 27.1, 32.6, 39.7, 45.6, 50.7],
        [17.4, 19.8, 23.7, 28.2, 34.5, 40.3, 43.0],
        [16.3, 17.1, 20.4, 24.4, 30.4, 36.6, 39.7],
    ]
    /// The first and last column here are not confirmed against the paper; they only matter for very low and very high values.
    private static let women = [
        [21.7, 23.9, 30.5, 37.6, 44.7, 51.3, 56.0],
        [19.0, 20.9, 25.3, 30.2, 36.1, 41.4, 45.8],
        [17.0, 18.8, 22.1, 26.7, 32.4, 38.4, 41.7],
        [16.0, 17.3, 19.9, 23.4, 27.6, 32.0, 35.9],
        [13.4, 14.6, 17.2, 20.0, 23.8, 27.0, 29.4],
        [13.1, 13.6, 15.6, 18.3, 20.8, 23.1, 24.1],
    ]

    public init?(vo2Max value: Double, age: Int, sex: BiologicalSex) {
        guard value.isFinite, value > 0, age >= 0 else { return nil }
        let row = (sex == .male ? Self.men : Self.women)[min(max(age / 10 - 2, 0), 5)]
        let percentile: Double
        if value < row[0] {
            percentile = max(1, 5 * value / row[0])
        } else if value > row[6] {
            // Beyond the last column: 15 % above it is taken as the 99th.
            percentile = min(99, 95 + 4 * (value - row[6]) / (0.15 * row[6]))
        } else {
            percentile = Stats.interpolate(value, zip(row, Self.columns).map { (x: $0, y: $1) }) ?? 50
        }
        self.init(percentile: percentile, isBeyondTable: age >= 80)
    }

    /// The value the whole app uses for a day: the median of the last 28 days, else the latest of the last 90.
    public static func current(on day: DayKey, readings: [DayKey: Double]) -> Double? {
        func values(_ days: Int) -> [Double] { day.lastDays(days).compactMap { readings[$0] }.filter { $0 > 0 && $0.isFinite } }
        return Stats.median(values(28)) ?? values(90).last
    }
}
