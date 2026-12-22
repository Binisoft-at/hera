import Foundation
import HeraBase

/// Glucose is only shown and never scored: people without diabetes have nearly constant values, there is no agreed
/// "better" within the normal range, and days with and without a sensor couldn't be compared. All values in mg/dl.
public enum Glucose {
    /// Healthy adults are inside 96 percent of the time (Shah 2019).
    public static let range = 70.0...140.0
    /// The range for people with diabetes (international consensus 2019).
    public static let diabetesRange = 70.0...180.0
    /// What sensors and meters can show. Anything else is a broken entry.
    static let plausible = 20.0...600.0
    /// Less than 70 percent of the expected values and an average would be about part of the day (consensus 2019).
    static let minimumCoverage = 0.7
    /// Sensors write every 1 to 15 minutes. Longer gaps mean single measurements from a finger.
    static let longestSensorGap = 20.0
    /// Somebody who only logs dinner has eaten before it all the same. A value from the finger later than this isn't called fasting.
    static let longestMorning: TimeInterval = 3 * 3_600
    /// The American Diabetes Association calls eight hours without food fasting.
    static let fastingHours = 8.0
    /// The American Diabetes Association calls a fasting value below 100 normal.
    public static let usualFastingLimit = 100.0

    /// The same factor as for blood tests.
    public static func millimolesPerLitre(_ milligramsPerDecilitre: Double) -> Double { milligramsPerDecilitre * GlucoseUnit.factor }

    /// Average, spread and time in range of some values. nil without usable ones.
    public static func summary(_ values: [Double]) -> GlucoseSummary? {
        let usable = values.filter { plausible.contains($0) }
        guard let mean = Stats.mean(usable) else { return nil }
        func share(_ range: ClosedRange<Double>) -> Double {
            Double(usable.count(where: { range.contains($0) })) / Double(usable.count) * 100
        }
        // The sample deviation (n − 1), as the consensus defines the CV.
        let variance = usable.count > 1 ? usable.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(usable.count - 1) : nil
        return GlucoseSummary(count: usable.count, mean: mean, deviation: variance.map { $0.squareRoot() },
                              inRange: share(range), inDiabetesRange: share(diabetesRange))
    }

    /// One day.
    /// - Parameters:
    ///   - samples: mg/dl with time; other days are ignored.
    ///   - wokeUp: end of the night, for the fasting value.
    ///   - firstFood: time of the first food entry of the day.
    ///   - lastFood: time of the last food entry before waking up. Fasting means at least eight hours without food.
    ///   - now: today only counts up to now.
    public static func day(_ day: DayKey, samples: [TimedSample], wokeUp: Date?, firstFood: Date?, lastFood: Date? = nil, now: Date,
                           timeZone: TimeZone) -> GlucoseDay {
        let start = day.start(in: timeZone), end = min(day.end(in: timeZone), now)
        // One value per minute: two apps often write the same sensor.
        var byMinute: [Int: Double] = [:]
        for sample in samples where plausible.contains(sample.value) && sample.start >= start && sample.start < end {
            byMinute[Int(sample.start.timeIntervalSince(start) / 60)] = sample.value
        }
        let minutes = byMinute.keys.sorted()
        let gap = Stats.median(zip(minutes, minutes.dropFirst()).map { Double($1 - $0) })
        let isSensor = gap.map { $0 <= longestSensorGap } ?? false
        var coverage: Double?
        if isSensor, let gap { coverage = min(1, Double(minutes.count) * gap / max(gap, end.timeIntervalSince(start) / 60)) }
        let isEnough = (coverage ?? 0) >= minimumCoverage
        return GlucoseDay(day: day, isSensor: isSensor, coverage: coverage, count: minutes.count,
                          summary: isEnough ? summary(minutes.compactMap { byMinute[$0] }) : nil,
                          fasting: fasting(minutes.compactMap { minute in byMinute[minute].map { (minute, $0) } }, start: start,
                                           isSensor: isSensor, wokeUp: wokeUp, firstFood: firstFood, lastFood: lastFood))
    }

    /// One day, with everything the fasting value needs.
    /// - Parameters:
    ///   - sleep: all recorded sleep around the day.
    ///   - meals: times of food entries, also of the evening before.
    public static func day(_ day: DayKey, samples: [TimedSample], sleep: [SleepSegmentRecord], meals: [Date], now: Date, timeZone: TimeZone) -> GlucoseDay {
        let woke = wokeUp(sleep, on: day, timeZone: timeZone), end = day.end(in: timeZone)
        let food = woke.flatMap { woke in meals.filter { $0 > woke && $0 < end }.min() }
        let before = woke.flatMap { woke in meals.filter { $0 <= woke }.max() }
        return self.day(day, samples: samples, wokeUp: woke, firstFood: food, lastFood: before, now: now, timeZone: timeZone)
    }

    /// The end of the main night: of all stretches of sleep that end on the day, the longest. Being awake for less than an hour belongs to
    /// the night. nil without a stretch of at least two hours.
    public static func wokeUp(_ sleep: [SleepSegmentRecord], on day: DayKey, timeZone: TimeZone) -> Date? {
        let start = day.start(in: timeZone), end = day.end(in: timeZone)
        let asleep = sleep.filter { part in
            part.stage != .inBed && part.stage != .awake && part.end > part.start && part.start < end && part.end > start.addingTimeInterval(-43_200)
        }.sorted { $0.start < $1.start }
        var stretches: [DateInterval] = []
        for part in asleep {
            if let last = stretches.last, part.start <= last.end.addingTimeInterval(3_600) {
                stretches[stretches.count - 1] = DateInterval(start: last.start, end: max(last.end, part.end))
            } else {
                stretches.append(DateInterval(start: part.start, end: part.end))
            }
        }
        return stretches.filter { $0.end >= start && $0.end < end && $0.duration >= 7_200 }.max { $0.duration < $1.duration }?.end
    }

    private static func fasting(_ values: [(minute: Int, value: Double)], start: Date, isSensor: Bool, wokeUp: Date?,
                                firstFood: Date?, lastFood: Date?) -> Double? {
        guard let wokeUp else { return nil }
        let from = max(wokeUp.addingTimeInterval(-45 * 60), lastFood?.addingTimeInterval(fastingHours * 3_600) ?? .distantPast)
        // A finger measurement comes some time after getting up. Without a logged breakfast an hour is the most that is
        // still likely to be before food.
        let latest = wokeUp.addingTimeInterval(isSensor ? 15 * 60 : firstFood == nil ? 3_600 : longestMorning)
        let to = min(latest, firstFood ?? latest)
        let found = values.filter { item in
            let date = start.addingTimeInterval(Double(item.minute) * 60)
            return date >= from && date <= to
        }.map(\.value)
        return isSensor ? Stats.median(found) : found.first
    }

    /// Several days as one, worked out from the stored days up to the newest one. nil unless 70 percent of the days have
    /// enough values.
    public static func period(_ days: [GlucoseDay], length: Int = 14) -> GlucoseSummary? {
        guard length > 0, let last = days.map(\.day).max() else { return nil }
        let known = days.filter { $0.day > last - length }.compactMap(\.summary)
        guard Double(known.count) >= minimumCoverage * Double(length) else { return nil }
        let count = known.reduce(0) { $0 + $1.count }
        guard count > 1 else { return nil }
        func average(_ value: (GlucoseSummary) -> Double) -> Double {
            known.reduce(0) { $0 + value($1) * Double($1.count) } / Double(count)
        }
        let mean = average(\.mean)
        // Spread within the days plus spread between them.
        let squares = known.reduce(0) { sum, day in
            let within = (day.deviation ?? 0) * (day.deviation ?? 0) * Double(day.count - 1)
            return sum + within + Double(day.count) * (day.mean - mean) * (day.mean - mean)
        }
        return GlucoseSummary(count: count, mean: mean, deviation: (squares / Double(count - 1)).squareRoot(),
                              inRange: average(\.inRange), inDiabetesRange: average(\.inDiabetesRange))
    }

    /// Three fasting values of 100 or more within 30 days. One value says nothing.
    public static func isWorthMentioning(_ days: [GlucoseDay], today: DayKey) -> Bool {
        isWorthMentioning(Dictionary(days.compactMap { day in day.fasting.map { (day.day, $0) } }) { first, _ in first }, today: today)
    }

    public static func isWorthMentioning(_ fasting: [DayKey: Double], today: DayKey) -> Bool {
        fasting.count { $0.key <= today && $0.key > today - 30 && $0.value >= usualFastingLimit } >= 3
    }

    /// "100 mg/dl" or "5.6 mmol/l", as the person knows it.
    private static func text(_ value: Double) -> String { MetricID.glucoseFasting.text(value) }
    private static func number(_ value: Double) -> String { MetricID.glucoseFasting.text(value, withUnit: false) }

    /// Calm, and no diagnosis.
    public static var worthMentioningText: String {
        tr("Your fasting value was at \(text(usualFastingLimit)) or above several times this month. Worth mentioning to your doctor. Sensors and meters are less exact than a laboratory.",
           "Dein Nüchternwert lag diesen Monat mehrmals bei \(text(usualFastingLimit)) oder darüber. Sprich das beim nächsten Arztbesuch an. Sensoren und Messgeräte sind ungenauer als ein Labor.")
    }

    public static var about: String {
        tr("Healthy adults average about \(text(99)), stay between \(number(range.lowerBound)) and \(number(range.upperBound)) for about 96% of the day and vary by about 17%. A rise after eating is normal. Glucose never changes a score.",
           "Gesunde Erwachsene liegen im Schnitt bei etwa \(text(99)), sind etwa 96\u{00A0}% des Tages zwischen \(number(range.lowerBound)) und \(number(range.upperBound)) und schwanken um etwa 17\u{00A0}%. Ein Anstieg nach dem Essen ist normal. Glukose ändert nie einen Wert.")
    }
}

/// Average, spread and time in range. Shares in percent.
public struct GlucoseSummary: Codable, Equatable, Sendable {
    public var count: Int
    public var mean: Double
    /// Standard deviation. nil with a single value.
    public var deviation: Double?
    public var inRange: Double
    /// Only shown to people who say that they have diabetes.
    public var inDiabetesRange: Double

    /// Coefficient of variation in percent.
    public var variability: Double? { deviation.map { $0 / mean * 100 } }

    public init(count: Int, mean: Double, deviation: Double?, inRange: Double, inDiabetesRange: Double) {
        self.count = count
        self.mean = mean
        self.deviation = deviation
        self.inRange = inRange
        self.inDiabetesRange = inDiabetesRange
    }
}

public struct GlucoseDay: Codable, Equatable, Sendable, Identifiable {
    public var day: DayKey
    /// Values from a sensor, not single measurements.
    public var isSensor: Bool
    /// Share of the expected values, 0…1. nil without a sensor.
    public var coverage: Double?
    public var count: Int
    /// nil when too much of the day is missing.
    public var summary: GlucoseSummary?
    /// The value around waking up, before food.
    public var fasting: Double?

    public var id: DayKey { day }

    public init(day: DayKey, isSensor: Bool, coverage: Double?, count: Int, summary: GlucoseSummary?, fasting: Double?) {
        self.day = day
        self.isSensor = isSensor
        self.coverage = coverage
        self.count = count
        self.summary = summary
        self.fasting = fasting
    }

    /// The day's values for the daily history.
    public var metrics: [MetricID: Double] {
        var result: [MetricID: Double] = [:]
        result[.glucoseAverage] = summary?.mean
        result[.glucoseFasting] = fasting
        result[.glucoseVariability] = summary?.variability
        result[.glucoseInRange] = summary?.inRange
        return result
    }
}
