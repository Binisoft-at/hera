import Foundation
import HeraBase

/// One blood pressure reading.
public struct BioPressureReading: Codable, Hashable, Sendable {
    public var day: DayKey
    public var systolic: Double
    public var diastolic: Double?

    public init(day: DayKey, systolic: Double, diastolic: Double? = nil) {
        self.day = day
        self.systolic = systolic
        self.diastolic = diastolic
    }
}

/// Daily values as the app keeps them. `fill` turns them into the averages Biological Age needs, over exactly the days
/// the weekly rule names. Days outside the window may be in here; they are ignored.
public struct BioDailySeries: Sendable {
    /// Days with the watch worn for at least 10 hours awake. Activity counts on these days only, and a day without
    /// training is then a real zero.
    public var wornDays: Set<DayKey>
    /// Minutes, only days with a main sleep.
    public var asleepMinutes: [DayKey: Double]
    public var napMinutes: [DayKey: Double]
    /// The sleep engine's regularity index for the window; `count` = valid pairs of days.
    public var sleepRegularity: BioSample?
    public var steps: [DayKey: Double]
    /// Minutes in each heart-rate zone, without the minutes inside strength workouts.
    public var zone2Minutes: [DayKey: Double]
    public var zone3Minutes: [DayKey: Double]
    public var zone45Minutes: [DayKey: Double]
    public var strengthMinutes: [DayKey: Double]
    public var restingHeartRate: [DayKey: Double]
    public var sleepingHeartRate: [DayKey: Double]
    public var hrv: [DayKey: Double]
    public var vo2Max: [DayKey: Double]
    /// Days with food logged only.
    public var nutritionScore: [DayKey: Double]
    /// Grams of pure alcohol, only days somebody knows about. A dry one is a zero.
    public var alcoholGrams: [DayKey: Double]
    public var cigarettes: [DayKey: Double]
    public var bloodPressure: [BioPressureReading]

    public init(wornDays: Set<DayKey> = [], asleepMinutes: [DayKey: Double] = [:], napMinutes: [DayKey: Double] = [:],
                sleepRegularity: BioSample? = nil, steps: [DayKey: Double] = [:], zone2Minutes: [DayKey: Double] = [:],
                zone3Minutes: [DayKey: Double] = [:], zone45Minutes: [DayKey: Double] = [:],
                strengthMinutes: [DayKey: Double] = [:], restingHeartRate: [DayKey: Double] = [:],
                sleepingHeartRate: [DayKey: Double] = [:], hrv: [DayKey: Double] = [:], vo2Max: [DayKey: Double] = [:],
                nutritionScore: [DayKey: Double] = [:], alcoholGrams: [DayKey: Double] = [:],
                cigarettes: [DayKey: Double] = [:], bloodPressure: [BioPressureReading] = []) {
        self.wornDays = wornDays
        self.asleepMinutes = asleepMinutes
        self.napMinutes = napMinutes
        self.sleepRegularity = sleepRegularity
        self.steps = steps
        self.zone2Minutes = zone2Minutes
        self.zone3Minutes = zone3Minutes
        self.zone45Minutes = zone45Minutes
        self.strengthMinutes = strengthMinutes
        self.restingHeartRate = restingHeartRate
        self.sleepingHeartRate = sleepingHeartRate
        self.hrv = hrv
        self.vo2Max = vo2Max
        self.nutritionScore = nutritionScore
        self.alcoholGrams = alcoholGrams
        self.cigarettes = cigarettes
        self.bloodPressure = bloodPressure
    }

    /// A drinking occasion counts as heavy from 60 g on (WHO's definition).
    static let heavyDrinkingGrams = 60.0

    /// Writes the averages for the result of `day` into `inputs`. Fields without data in the series are set to nil.
    public func fill(_ inputs: inout BioInputs, for day: DayKey) {
        let end = BioWeek.dataEnd(for: day)
        let sleep = asleepMinutes.reduce(into: [DayKey: Double]()) { $0[$1.key] = ($1.value + (napMinutes[$1.key] ?? 0)) / 60 }
        inputs.daysWithData = wornDays.lazy.filter { $0 <= end }.count
        inputs.sleepHours = Self.mean(sleep, endingOn: end)
        inputs.sleepRegularity = sleepRegularity
        inputs.stepsPerDay = Self.mean(steps.filter { wornDays.contains($0.key) }, endingOn: end)
        let zones = [zone2Minutes, zone3Minutes, zone45Minutes].map { Self.perWeek($0, wornDays: wornDays, endingOn: end) }
        if let two = zones[0], let three = zones[1], let hard = zones[2] {
            inputs.zoneMinutesPerWeek = BioZoneMinutes(zone2: two.value, zone3: three.value, zone45: hard.value)
            inputs.zoneDays = two.count
        } else {
            inputs.zoneMinutesPerWeek = nil
            inputs.zoneDays = 0
        }
        inputs.strengthMinutesPerWeek = Self.perWeek(strengthMinutes, wornDays: wornDays, endingOn: end)
        inputs.restingHeartRate = Self.median(restingHeartRate, endingOn: end)
        inputs.sleepingHeartRate = Self.median(sleepingHeartRate, endingOn: end)
        inputs.hrv = Self.median(hrv, endingOn: end)
        inputs.vo2Max = Self.vo2Max(vo2Max, endingOn: end)
        inputs.nutritionScore = Self.mean(nutritionScore, endingOn: end)
        inputs.alcoholGramsPerDay = Self.mean(alcoholGrams, endingOn: end)
        inputs.heavyDrinkingDays = inputs.alcoholGramsPerDay.map { _ in
            Self.values(alcoholGrams, endingOn: end, days: BioWeek.windowDays).filter { $0 >= Self.heavyDrinkingGrams }.count
        }
        inputs.cigarettesPerDay = Self.mean(cigarettes, endingOn: end)
        inputs.bloodPressure = Self.bloodPressure(bloodPressure, endingOn: end)
        // Two readings of one day: the higher one, so a warning is never lost to the order they came in.
        inputs.latestBloodPressure = bloodPressure.filter { $0.day <= day && $0.systolic.isFinite && $0.systolic > 0 }
            .max { ($0.day, $0.systolic) < ($1.day, $1.systolic) }
    }

    /// Mean of the days with data in 28 days.
    public static func mean(_ series: [DayKey: Double], endingOn end: DayKey) -> BioSample? {
        sample(series, endingOn: end, Stats.mean)
    }

    /// Median of the days with data in 28 days; one feverish day can't move it.
    public static func median(_ series: [DayKey: Double], endingOn end: DayKey) -> BioSample? {
        sample(series, endingOn: end, Stats.median)
    }

    /// Minutes per week: the sum of 28 days by 4. When the watch data start inside the window, only the weeks since then
    /// count, so the first month isn't halved.
    public static func perWeek(_ minutes: [DayKey: Double], wornDays: Set<DayKey>, endingOn end: DayKey) -> BioSample? {
        let window = end.lastDays(BioWeek.windowDays)
        let hasOlder = wornDays.contains { $0 < window[0] }
        guard let first = window.first(where: wornDays.contains) else { return nil }
        let days = hasOlder ? BioWeek.windowDays : max(7, end - first + 1)
        let sum = values(minutes, endingOn: end, days: BioWeek.windowDays).reduce(0, +)
        let worn = window.filter(wornDays.contains)
        return BioSample(sum / Double(days) * 7, count: worn.count, lastDay: worn.last)
    }

    /// Median of 28 days, otherwise the latest estimate of 90 days; `count` = estimates in 90 days.
    public static func vo2Max(_ series: [DayKey: Double], endingOn end: DayKey) -> BioSample? {
        let recent = end.lastDays(BioQuality.freshDays).filter { series[$0]?.isFinite == true }
        guard let last = recent.last, let latest = series[last] else { return nil }
        let value = Stats.median(values(series, endingOn: end, days: BioWeek.windowDays)) ?? latest
        return BioSample(value, count: recent.count, lastDay: last)
    }

    /// Median of 90 days. Without a reading in that time, the last 90 days that had one.
    public static func bloodPressure(_ readings: [BioPressureReading], endingOn end: DayKey) -> BioBloodPressure? {
        let known = readings.filter { $0.day <= end && $0.systolic.isFinite && $0.systolic > 0 }
        guard let last = known.map(\.day).max() else { return nil }
        let newest = last > end - BioQuality.freshDays ? end : last
        let used = known.filter { $0.day > newest - BioQuality.freshDays }
        guard let systolic = Stats.median(used.map(\.systolic)) else { return nil }
        let diastolic = Stats.median(used.compactMap(\.diastolic).filter { $0.isFinite && $0 > 0 })
        return BioBloodPressure(systolic: systolic, diastolic: diastolic, readings: used.count,
                                days: Set(used.map(\.day)).count, lastDay: last)
    }

    private static func values(_ series: [DayKey: Double], endingOn end: DayKey, days: Int) -> [Double] {
        end.lastDays(days).compactMap { series[$0] }.filter(\.isFinite)
    }

    private static func sample(_ series: [DayKey: Double], endingOn end: DayKey, _ summary: ([Double]) -> Double?) -> BioSample? {
        let days = end.lastDays(BioWeek.windowDays).filter { series[$0]?.isFinite == true }
        guard let value = summary(days.compactMap { series[$0] }) else { return nil }
        return BioSample(value, count: days.count, lastDay: days.last)
    }
}
