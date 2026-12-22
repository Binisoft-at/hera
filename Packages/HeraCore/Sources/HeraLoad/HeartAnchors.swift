import Foundation
import HeraBase

public enum MaxHeartRateSource: String, Codable, Sendable {
    /// From the age alone.
    case age
    /// From hard workouts.
    case observed
    /// Entered from a lab or field test.
    case manual
}

/// The max heart rate Hera uses, and how sure it is.
public struct MaxHeartRate: Codable, Equatable, Sendable {
    public var bpm: Double
    /// Standard deviation in bpm.
    public var sigma: Double
    public var source: MaxHeartRateSource
    /// The day from which this value counts. Finished days before it keep theirs.
    public var effectiveFrom: DayKey
    /// All-out workouts behind the value, 0…3.
    public var allOutPeaks: Int
    public var isAgeKnown: Bool

    public init(bpm: Double, sigma: Double, source: MaxHeartRateSource, effectiveFrom: DayKey, allOutPeaks: Int = 0,
                isAgeKnown: Bool = true) {
        self.bpm = bpm
        self.sigma = sigma
        self.source = source
        self.effectiveFrom = effectiveFrom
        self.allOutPeaks = allOutPeaks
        self.isAgeKnown = isAgeKnown
    }
}

/// The two heart rates that every zone, minute and target of a day is measured with. `resting` is Apple's awake value;
/// the heart rate asleep belongs to Recovery and never mixes with it.
public struct HeartAnchors: Codable, Equatable, Sendable {
    public var resting: Double
    /// Days with an awake resting heart rate behind `resting`, 0…28. 0 = a stand-in is used.
    public var restingDays: Int
    public var maximum: MaxHeartRate
    /// False when the measured values were too close together to be real and general values took their place.
    public var isPlausible: Bool

    public init(resting: Double, restingDays: Int, maximum: MaxHeartRate, isPlausible: Bool = true) {
        self.resting = resting
        self.restingDays = restingDays
        self.maximum = maximum
        self.isPlausible = isPlausible
    }

    /// A smaller distance between resting and max can't be real; it would make every stair a sprint.
    static let smallestReserve = 60.0

    /// Share of the heart rate reserve (Karvonen), 0…1.
    public func reserve(_ bpm: Double) -> Double {
        Stats.clamp((bpm - resting) / max(maximum.bpm - resting, Self.smallestReserve), 0, 1)
    }

    public func bpm(atReserve reserve: Double) -> Double { resting + reserve * (maximum.bpm - resting) }

    public func zone(_ bpm: Double) -> HeartZone { HeartZone(reserve: reserve(bpm)) }

    /// First and last whole bpm of a zone. The first zone has no lower end and the last no upper one.
    public func bpmRange(of zone: HeartZone) -> (low: Int?, high: Int?) {
        func first(_ zone: HeartZone) -> Int { Int((bpm(atReserve: zone.lowerBorder) - 1e-6).rounded(.up)) }
        return (zone == .veryLight ? nil : first(zone),
                HeartZone(rawValue: zone.rawValue + 1).map { first($0) - 1 })
    }

    /// The same anchors with the max moved, for the likely range of a score.
    func shiftingMaximum(by bpm: Double) -> HeartAnchors {
        var copy = self
        copy.maximum.bpm += bpm
        return copy
    }
}

/// The only zone definition in the app, by share of the heart rate reserve.
public enum HeartZone: Int, Codable, CaseIterable, Comparable, Identifiable, Sendable {
    case veryLight, light, moderate, hardAerobic, threshold, maximum

    public var id: Int { rawValue }

    /// 40 % and 60 % are the ACSM borders of moderate and vigorous, 80 % lies near the second threshold,
    /// 90 % is near-maximal.
    public var lowerBorder: Double { [0, 0.30, 0.40, 0.60, 0.80, 0.90][rawValue] }

    public init(reserve: Double) {
        // The small addition keeps a value that is exactly on a border in the upper zone despite rounding.
        let zone = Self.allCases.last { reserve + HeartZone.tolerance >= $0.lowerBorder }
        self = zone ?? .veryLight
    }

    static let tolerance = 1e-9

    public static func < (a: HeartZone, b: HeartZone) -> Bool { a.rawValue < b.rawValue }

    public var title: String {
        switch self {
        case .veryLight: tr("Very light", "Sehr leicht")
        case .light: tr("Light", "Leicht")
        case .moderate: tr("Moderate", "Moderat")
        case .hardAerobic: tr("Hard aerobic", "Intensiv")
        case .threshold: tr("Threshold", "Schwelle")
        case .maximum: tr("Maximum", "Maximal")
        }
    }

    /// "Zone 2".
    public var shortTitle: String { "Zone \(rawValue)" }
}

/// Finds a person's resting and max heart rate from their own data.
public enum HeartAnchorEngine {
    /// A rounded adult value while nothing has been measured.
    static let defaultResting = 65.0
    /// The awake value lies about this much above the one asleep.
    static let awakeAboveAsleep = 5.0
    static let restingWindow = 28
    static let peakWindow = 365

    // MARK: Resting

    /// Median of the 28 days before `day`. The day itself is left out because the watch may still correct it, and so a
    /// finished day stays as it is. The median ignores ill days. Without a value the heart rate asleep stands in.
    public static func resting(before day: DayKey, restingHeartRates: [DayKey: Double],
                               sleepingHeartRates: [DayKey: Double] = [:]) -> (bpm: Double, days: Int) {
        func recent(_ series: [DayKey: Double]) -> [Double] {
            (day - 1).lastDays(restingWindow).compactMap { series[$0] }.filter { $0 > 20 && $0 < 200 }
        }
        let values = recent(restingHeartRates)
        let typical = (values.count >= 3 ? Stats.median(values) : Stats.mean(values))
            ?? Stats.median(recent(sleepingHeartRates)).map { $0 + awakeAboveAsleep } ?? defaultResting
        return (Stats.clamp(typical, 35, 100), values.count)
    }

    // MARK: Maximum

    /// Tanaka's formula; without an age a middle value with a wider error.
    static func prior(age: Int?) -> (bpm: Double, sigma: Double) {
        guard let age else { return (180, 15) }
        return (208 - 0.7 * Double(min(age, 110)), 10)
    }

    /// Max heart rate that counts on `day`. Reviewed on the first of each month with the workouts before it, and at once
    /// when a confirmed peak is higher, so a day's value never depends on later workouts. During setup pass today as
    /// `reviewed`, so the workouts of this month count too.
    public static func maximum(on day: DayKey, workouts: [WorkoutRecord], profile: Profile, timeZone: TimeZone,
                               reviewed: DayKey? = nil) -> MaxHeartRate {
        let review = min(reviewed ?? day.monthStart, day)
        let age = profile.age(on: review) ?? profile.age(on: day)
        let prior = prior(age: age)
        let peaks = workouts.compactMap { workout -> (day: DayKey, bpm: Double, workout: WorkoutRecord)? in
            guard let peak = workout.peakHeartRate, peak >= 100, peak <= highestPlausible else { return nil }
            let date = DayKey(workout.start, timeZone: timeZone)
            guard date <= day, day - date <= peakWindow else { return nil }
            return (date, peak, workout)
        }

        var result: MaxHeartRate
        if let manual = profile.manualMaxHeartRate, manual >= 100, manual <= 230 {
            // A test is good to about 3 bpm.
            result = MaxHeartRate(bpm: manual, sigma: 3, source: .manual, effectiveFrom: review, isAgeKnown: age != nil)
        } else {
            let allOut = peaks.filter { $0.day < review && isAllOut($0.workout, peak: $0.bpm, prior: prior.bpm) }
                .map(\.bpm).sorted(by: >).prefix(3)
            result = combine(prior: prior, allOut: Array(allOut))
            result.effectiveFrom = review
            result.isAgeKnown = age != nil
        }

        if let confirmed = confirmedPeak(peaks.map { ($0.day, $0.bpm) }, above: result.bpm) {
            result.bpm = confirmed.bpm
            result.effectiveFrom = max(review, confirmed.day)
            if result.source == .age { result.source = .observed }
        }
        return result
    }

    /// Precision weighting of the formula with the highest all-out peaks. A peak in training lies a little (3 bpm) below
    /// a lab maximum and scatters by about 5 bpm.
    static func combine(prior: (bpm: Double, sigma: Double), allOut: [Double]) -> MaxHeartRate {
        let priorWeight = 1 / (prior.sigma * prior.sigma), peakWeight = Double(allOut.count) / 25
        let peak = (Stats.mean(allOut) ?? 0) + 3
        let weight = priorWeight + peakWeight
        return MaxHeartRate(bpm: (prior.bpm * priorWeight + peak * peakWeight) / weight, sigma: (1 / weight).squareRoot(),
                            source: allOut.isEmpty ? .age : .observed, effectiveFrom: DayKey(number: 0), allOutPeaks: allOut.count)
    }

    /// Strength is left out: a hard set never reaches the max heart rate and would pull the estimate down.
    static func isAllOut(_ workout: WorkoutRecord, peak: Double, prior: Double) -> Bool {
        switch workout.kind {
        case .running, .cycling, .rowing, .swimming, .hiit, .stairs, .crossCountrySkiing, .football, .tennis, .racket: break
        default: return false
        }
        return (workout.bestEffort ?? 0) >= 9 && workout.activeMinutes >= 10 && peak >= 0.90 * prior
    }

    /// A peak above `known`: seen on two days (within 3 bpm), or once, and then it raises the value by at most 5 bpm.
    /// Guards against the wrist sensor locking on to the step rate.
    static func confirmedPeak(_ peaks: [(day: DayKey, bpm: Double)], above known: Double) -> (day: DayKey, bpm: Double)? {
        let sorted = peaks.filter { $0.bpm > known - 3 }.sorted { ($1.bpm, $0.day) < ($0.bpm, $1.day) }
        guard let top = sorted.first, top.bpm > known else { return nil }
        var best: (day: DayKey, bpm: Double)?
        for (index, peak) in sorted.enumerated() where peak.bpm > known {
            if let partner = sorted[(index + 1)...].first(where: { $0.bpm >= peak.bpm - 3 && $0.day != peak.day }) {
                best = (max(peak.day, partner.day), peak.bpm)
                break
            }
        }
        let base = best?.bpm ?? known
        let single = min(top.bpm, base + 5)
        return single > base ? (top.day, single) : best
    }

    /// Higher values on the wrist are artefacts.
    static let highestPlausible = 220.0

    /// Peak of a workout for `WorkoutRecord.peakHeartRate`: the highest 30-second rolling median with at least four
    /// samples in the window, so a single wrong reading can't raise it.
    ///
    /// Apple Health merges equal readings of older workouts into one with a duration. Taken apart again, they count as the
    /// readings they were.
    public static func peak(of samples: [TimedSample]) -> Double? {
        let clean = samples.filter { $0.value >= 30 && $0.value <= highestPlausible }.flatMap(readings).sorted { $0.start < $1.start }
        var best: Double?
        var first = 0
        for last in clean.indices {
            while clean[last].start.timeIntervalSince(clean[first].start) > 30 { first += 1 }
            guard last - first >= 3, let median = Stats.median(clean[first...last].map(\.value)) else { continue }
            best = max(best ?? median, median)
        }
        return best
    }

    /// The watch reads about every five seconds during a workout. A reading never stands for more than a minute.
    private static func readings(_ sample: TimedSample) -> [TimedSample] {
        let more = Int(Stats.clamp(sample.end.timeIntervalSince(sample.start), 0, 60) / 5)
        return (0...more).map { TimedSample(start: sample.start.addingTimeInterval(Double($0) * 5), value: sample.value) }
    }

    // MARK: Both

    /// Anchors for a day. While the history is read for the first time (and during the first 42 days), pass the
    /// `maximum` of today for every day, so early days don't suffer from workouts Hera hadn't seen yet.
    public static func anchors(on day: DayKey, restingHeartRates: [DayKey: Double], sleepingHeartRates: [DayKey: Double] = [:],
                               workouts: [WorkoutRecord], profile: Profile, timeZone: TimeZone,
                               maximum known: MaxHeartRate? = nil) -> HeartAnchors {
        let rest = resting(before: day, restingHeartRates: restingHeartRates, sleepingHeartRates: sleepingHeartRates)
        let top = known ?? maximum(on: day, workouts: workouts, profile: profile, timeZone: timeZone)
        var anchors = HeartAnchors(resting: rest.bpm, restingDays: rest.days, maximum: top)
        guard !(top.bpm - rest.bpm >= HeartAnchors.smallestReserve) else { return anchors }
        // Too close together: first distrust the max, then the resting value.
        let prior = prior(age: profile.age(on: day))
        anchors.isPlausible = false
        anchors.maximum = MaxHeartRate(bpm: prior.bpm, sigma: prior.sigma, source: .age, effectiveFrom: top.effectiveFrom,
                                       isAgeKnown: top.isAgeKnown)
        anchors.resting = min(rest.bpm, prior.bpm - HeartAnchors.smallestReserve)
        return anchors
    }
}
