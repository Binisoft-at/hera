import Foundation
import HeraBase
import HeraBio
import HeraJournal
import HeraSleep

/// Feeds Biological Age with the days Hera has calculated: one result per week, for every week with enough data.
public struct BioAgeHistory: Sendable {
    /// A day counts as worn from ten hours with a heart rate while awake.
    static let wornMinutes = 600

    private let daily: BioDailySeries
    private let regularity: [DayKey: BioSample]
    private let waist, grip, bodyFat, weight: [DayKey: Double]
    private let person: BioInputs
    private let firstDay: DayKey?

    /// - Parameters:
    ///   - memories: all days, or at least the four weeks before the first result.
    ///   - alcohol: grams of pure alcohol per day from the journal, days with an entry only.
    public init(memories: [DayMemory], series: [MetricID: MetricSeries], alcohol: [DayKey: Double] = [:], cigarettes: [DayKey: Double] = [:],
                blood: [BioBloodValue] = [], profile: Profile, answers: BioAnswers) {
        func days(_ metric: MetricID) -> [DayKey: Double] { series[metric]?.dictionary() ?? [:] }
        var worn: Set<DayKey> = [], zones: [[DayKey: Double]] = [[:], [:], [:]], regularity: [DayKey: BioSample] = [:]
        for memory in memories {
            if Double(memory.wornMinutes) - (memory.timeAsleep ?? 0) >= Double(Self.wornMinutes) { worn.insert(memory.day) }
            if let index = memory.regularity { regularity[memory.day] = BioSample(index, count: memory.regularityPairs, lastDay: memory.day) }
            guard memory.cardioZones.count >= 6 else { continue }
            zones[0][memory.day] = memory.cardioZones[2]
            zones[1][memory.day] = memory.cardioZones[3]
            zones[2][memory.day] = memory.cardioZones[4] + memory.cardioZones[5]
        }
        let upper = days(.systolic), lower = days(.diastolic)
        daily = BioDailySeries(
            wornDays: worn, asleepMinutes: days(.timeAsleep), napMinutes: days(.napMinutes), steps: days(.steps),
            zone2Minutes: zones[0], zone3Minutes: zones[1], zone45Minutes: zones[2], strengthMinutes: days(.strengthMinutes),
            restingHeartRate: days(.restingHeartRate), sleepingHeartRate: days(.sleepingHeartRate), hrv: days(.hrv), vo2Max: days(.vo2Max),
            nutritionScore: days(.nutrition), alcoholGrams: alcohol, cigarettes: cigarettes,
            bloodPressure: upper.map { BioPressureReading(day: $0.key, systolic: $0.value, diastolic: lower[$0.key]) })
        self.regularity = regularity
        waist = days(.waist)
        grip = days(.gripStrength)
        bodyFat = days(.bodyFat)
        weight = days(.weight)
        var person = BioInputs(profile: profile, answers: answers)
        person.blood = blood
        self.person = person
        firstDay = worn.min()
    }

    /// What the result of a day is calculated from.
    public func inputs(for day: DayKey) -> BioInputs {
        var inputs = person
        var daily = daily
        let end = BioWeek.dataEnd(for: day)
        // The night of the last Sunday, or the latest one of the week before.
        daily.sleepRegularity = end.lastDays(7).reversed().lazy.compactMap { regularity[$0] }.first
        daily.fill(&inputs, for: day)
        func latest(_ values: [DayKey: Double]) -> BioMeasurement? {
            values.filter { $0.key <= day }.max { $0.key < $1.key }.map { BioMeasurement($0.value, on: $0.key) }
        }
        inputs.waistCm = latest(waist)
        inputs.gripKg = latest(grip)
        inputs.bodyFatPercent = latest(bodyFat)
        inputs.weightKg = latest(weight)
        return inputs
    }

    /// Adds what is missing up to today: every Monday since the first data, at most `weeks` back, and today's own result.
    /// This week's Monday comes first too, so a number that hasn't changed since then carries its date and not today's.
    public func update(_ history: [BioAgeResult], today: DayKey, weeks: Int = 104) -> [BioAgeResult] {
        var history = history.filter { $0.algorithm == BioAgeEngine.algorithm }
        guard let firstDay else {
            return history.storing(BioAgeEngine.evaluate(inputs(for: today), on: today, history: history))
        }
        let thisWeek = BioWeek.update(for: today)
        var week = max(BioWeek.update(for: firstDay + BioAgeEngine.minimumDays + 6), thisWeek - 7 * weeks)
        let known = Set(history.filter(\.hasNumber).map(\.week))
        while week <= thisWeek {
            if !known.contains(week) {
                let earlier = history.filter { $0.week < week }
                history = history.storing(BioAgeEngine.evaluate(inputs(for: week), on: week, history: earlier))
            }
            week = week + 7
        }
        return history.storing(BioAgeEngine.evaluate(inputs(for: today), on: today, history: history))
    }
}

public extension [BioAgeResult] {
    /// One value per week for the chart, on the Monday it belongs to.
    var series: MetricSeries {
        MetricSeries(Dictionary(compactMap { result in result.heraAge.map { (result.week, $0) } }) { _, new in new })
    }
}
