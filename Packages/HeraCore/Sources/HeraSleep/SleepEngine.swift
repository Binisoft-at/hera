import Foundation
import HeraBase
internal import SerenaCore

/// Hera's sleep. The night, the score, the need, the debt and the bedtime come from Serena's engine, so the owner's
/// apps show one sleep score and not two. This file only translates between Hera's days and that engine.
///
/// Left out on purpose, because Serena's engine decides (ideas of the sleep research, sections 4 to 6):
/// - the score with nine parts (separate parts for regularity and heart rate dip, a cap for short nights, stages judged
///   against the person's own median). The time of waking up is part of the timing;
/// - the need from the 70th percentile of all nights, the training part from Hera's strain, the bank with a daily
///   factor of 0.87 and its limits;
/// - a bedtime at most one hour before the usual one, and time in bed stretched by the usual efficiency;
/// - night rules with gaps of 60 minutes, awakenings from five minutes, a regularity pause after a time zone change;
/// - no score with less than two hours of sleep: such a night gets a hint and low confidence instead;
/// - keeping a nap or a doze between 18:00 and noon apart from the night. `SleepNight.mainSleepStart` tells when the night
///   itself began;
/// - leaving out the iPhone's time in bed that only follows the sleep schedule. It counts when nothing else knows the time in
///   bed: no sleep app, no ring and no entered time, and never when it began more than three hours before the sleep.
/// The regularity index and the heart rate dip are still shown, each with its own chart, but don't enter the score.
public enum SleepEngine {
    /// Goes into `ScoreResult.engine`.
    public static let version = "sleep.serena.v3"
    /// A night needs this many days before it to be judged like in Serena.
    public static let historyDays = SleepHistory.lookBackDays
    /// Nights before the usual middle of the night is known. Until then the score says it is still learning.
    public static let calibrationNights = 3
    /// The person's own usual values come from the two weeks before, the same window as the usual middle.
    private static let usualDays = 14
    /// Recorded nights below this are probably not complete (sleep research, section 4, rule 3).
    static let shortNightMinutes = 180.0

    /// The nights of a range, by the day of waking up. Days without a night are left out.
    /// - Parameters:
    ///   - days: Apple Health days in any order. For one night, hand in that day and the `historyDays` before it.
    ///   - range: the nights wanted; nil = every day handed in.
    ///   - notes: entered bed times by wake-up day (from Serena's diary or a tap in Hera).
    ///   - serena: Serena's own numbers by wake-up day. They come before everything calculated here.
    ///   - outlook: what Serena said about a night she hasn't delivered yet. With her basic need the score is hers from the first look.
    ///   - timeZone: Serena reads all nights in the time zone of the device; hand in the same one.
    public static func analyse(days: [HealthDay], range: ClosedRange<DayKey>? = nil, notes: [DayKey: SleepNote] = [:],
                               serena: [DayKey: SerenaNight] = [:], outlook: SerenaTonight? = nil, profile: Profile,
                               settings: SleepSettings = SleepSettings(), timeZone: TimeZone) -> [DayKey: SleepNight] {
        let history = SleepHistory(days: days, notes: notes, serena: serena, profile: profile, settings: settings, timeZone: timeZone,
                                   from: range.map { $0.lowerBound.number - historyDays })
        var result: [DayKey: SleepNight] = [:]
        for entry in history.entries {
            let day = DayKey(number: entry.number)
            guard range.map({ $0.contains(day) }) ?? true else { continue }
            result[day] = night(entry, in: history, outlook: outlook)
        }
        return result
    }

    /// Tonight: the need, and when to wind down and turn off the lights for the planned wake-up. Before five in the
    /// morning "tonight" is still the night that is running.
    /// - Parameter outlook: what Serena says about tonight. It counts when it is about the same night.
    public static func tonight(days: [HealthDay], notes: [DayKey: SleepNote] = [:], serena: [DayKey: SerenaNight] = [:],
                               outlook: SerenaTonight? = nil, profile: Profile, settings: SleepSettings = SleepSettings(), now: Date,
                               timeZone: TimeZone) -> BedtimePlan? {
        let today = DayKey(now, timeZone: timeZone)
        let history = SleepHistory(days: days, notes: notes, serena: serena, profile: profile, settings: settings, timeZone: timeZone,
                                   from: today.number - historyDays)
        let wakeDay = DayAnalysis.tonightWakeDay(now: now, logs: Array(history.logs.values), clock: history.clock)
        guard let day = DayKey(wakeDay) else { return nil }
        let (own, debt) = history.need(for: day.number)
        var need = SleepNeedParts(own), bank = SleepBank(debt, day: day - 1)
        if let outlook, outlook.day == day {
            need.take(total: outlook.needMinutes, base: outlook.baseNeedMinutes)
            bank?.take(debt: outlook.debtMinutes, balance: nil)
        }
        let settings = history.planned(for: day), plan = settings.plan(wakeDay: wakeDay, clock: history.clock)
        let latency = BedtimeAdvisor.typicalLatency(history.rhythm.map(\.night))
        guard let advice = BedtimeAdvisor.recommend(plan: plan, needMinutes: Double(need.totalMinutes), latencyMinutes: latency,
                                                    settings: settings, clock: history.clock) else { return nil }
        return BedtimePlan(day: day, timeZoneID: timeZone.identifier, windDown: advice.windDownAt, lightsOut: advice.lightsOut,
                           wake: advice.wake, hasAlarm: plan.alarmOn, need: need, latencyMinutes: advice.latencyMinutes, bank: bank)
    }

    // MARK: One night

    private static func night(_ entry: SleepHistory.Entry, in history: SleepHistory, outlook: SerenaTonight?) -> SleepNight? {
        let day = DayKey(number: entry.number)
        let clock = history.clock
        let metrics = entry.metrics, serena = history.serena[entry.number]
        let own = history.need(for: entry.number).need
        var need = SleepNeedParts(own)
        if let serena {
            need.take(total: serena.needMinutes, base: serena.baseNeedMinutes)
        } else if let outlook, outlook.day == day {
            // What training, naps and debt add is known better by now than when she wrote it.
            need.take(total: need.totalMinutes + outlook.baseNeedMinutes - need.baseMinutes, base: outlook.baseNeedMinutes)
        }
        let debt = history.debt(through: entry.number, needMinutes: Double(need.baseMinutes))
        guard let bank = SleepBank(debt, day: day) else { return nil }

        let before = history.entries(from: entry.number - usualDays, to: entry.number - 1)
        func usual(_ time: KeyPath<SleepHistory.Entry, Int>) -> Int? {
            SleepScore.regularClockTime(Dictionary(uniqueKeysWithValues: before.map { (DayKey(number: $0.number).text, $0[keyPath: time]) }),
                                        before: day.text, days: usualDays, minimumNights: calibrationNights)
        }
        let usualMiddle = usual(\.middle), usualWake = usual(\.wake)
        let target = history.weekIsSuggested ? nil : history.settings.plan(wakeDay: day.text, clock: clock).bedtime
        let score = SleepScore.compute(metrics: metrics, needMinutes: Double(need.totalMinutes), regularMidpoint: usualMiddle,
                                       regularWake: usualWake, targetBedtime: target, age: history.age, clock: clock)

        func onClock(_ date: Date) -> Int {
            clock.minutesAfterMidnight(date) + (DayKey(date, timeZone: history.timeZone) - day) * 1_440
        }
        let timing = SleepTiming(lightsOut: onClock(metrics.inBedStart), fellAsleep: onClock(metrics.sleepOnset),
                                 wokeUp: onClock(metrics.finalWake), middle: onClock(metrics.midpoint),
                                 usualMiddle: usualMiddle, usualWake: usualWake, targetBedtime: target)
        let recorded = history.healthNights[entry.number]
        // Who enters the time awake knows how long it was, but not how often.
        let seesBreaks = metrics.interruptionsMeasured, countsBreaks = metrics.awakeningsMeasured
        let fortnight = history.regularity(endingOn: entry.number, days: 14)
        let month = history.regularity(endingOn: entry.number, days: 28)
        var night = SleepNight(
            day: day, timeZoneID: history.timeZone.identifier, sourceName: recorded?.source.displayName,
            otherSourceNames: recorded?.otherSources.map(\.displayName) ?? [], usesNote: entry.usesNote,
            spans: spans(recorded, history.logs[entry.number], metrics), inBedStart: metrics.inBedStart,
            inBedEnd: metrics.inBedEnd, fellAsleep: metrics.sleepOnset, wokeUp: metrics.finalWake,
            asleepMinutes: metrics.asleepMinutes, inBedMinutes: metrics.inBedMinutes, efficiency: metrics.efficiency * 100,
            latencyMinutes: metrics.latencyMinutes, awakeMinutes: seesBreaks ? metrics.wasoMinutes : nil,
            awakenings: countsBreaks ? metrics.awakenings : nil, longestStretchMinutes: countsBreaks ? metrics.longestBoutMinutes : nil,
            stages: stages(metrics, age: history.age), heartRateDip: history.heartRateDip(entry.number),
            napsBefore: history.napsBefore(entry.number).map(SleepNap.init),
            need: need, bank: bank,
            regularity: SleepRhythm(index: fortnight.sri, monthIndex: month.sri, dayPairs: fortnight.dayPairs, monthPairs: month.dayPairs,
                                    bedtimeSpread: fortnight.onsetSpread, wakeSpread: fortnight.wakeSpread),
            timing: timing,
            score: result(score, metrics: metrics, timing: timing, before: before, onClock: onClock,
                          known: own.base.nightsOfData, isRecorded: recorded != nil))
        if let serena { night.take(serena, isAlone: history.onlySerena.contains(entry.number)) }
        return night
    }

    private static func spans(_ recorded: HealthNight?, _ log: NightLog?, _ metrics: NightMetrics) -> [SleepSpan] {
        if let recorded {
            return recorded.segments.map { SleepSpan(start: $0.start, end: $0.end, stage: SleepStageKind($0.stage)) }
        }
        // A night from entered times: asleep from start to end. Where the known time awake lay, nobody knows.
        return [SleepSpan(start: metrics.sleepOnset, end: metrics.finalWake, stage: .unspecified)]
    }

    private static func stages(_ metrics: NightMetrics, age: Int?) -> SleepStages? {
        guard metrics.hasStages else { return nil }
        let ranges = SleepScore.healthyRanges(age: age)
        func percent(_ range: ClosedRange<Double>) -> ClosedRange<Double> { range.lowerBound * 100...range.upperBound * 100 }
        return SleepStages(deepMinutes: metrics.deepMinutes, remMinutes: metrics.remMinutes, coreMinutes: metrics.coreMinutes,
                           healthyDeep: percent(ranges.deep), healthyREM: percent(ranges.rem),
                           minutesToREM: metrics.remLatencyMinutes)
    }

    private static func result(_ score: SleepScore, metrics: NightMetrics, timing: SleepTiming,
                               before: ArraySlice<SleepHistory.Entry>, onClock: (Date) -> Int, known: Int,
                               isRecorded: Bool) -> ScoreResult {
        // Usual values need as many nights as the usual middle of the night.
        func usual(_ value: (NightMetrics) -> Double?) -> Double? {
            let values = before.compactMap { value($0.metrics) }
            return values.count >= calibrationNights ? Stats.median(values) : nil
        }
        let usualOnset = before.count >= calibrationNights
            ? ClockMinutes.mean(before.map { onClock($0.metrics.sleepOnset) }).map(ClockMinutes.aroundMidnight).map(Double.init) : nil

        let drivers = SleepDriver.allCases.map { driver -> ScoreDriver in
            let value: Double?, typical: Double?
            switch driver {
            case .duration: (value, typical) = (metrics.asleepMinutes, usual(\.asleepMinutes))
            case .continuity: (value, typical) = (metrics.efficiencyMeasured ? metrics.efficiency * 100 : nil, usual { $0.efficiencyMeasured ? $0.efficiency * 100 : nil })
            case .timing: (value, typical) = (Double(timing.fellAsleep), usualOnset)
            case .depth: (value, typical) = (metrics.hasStages ? metrics.deepMinutes : nil, usual { $0.hasStages ? $0.deepMinutes : nil })
            case .latency: (value, typical) = (metrics.latencyMinutes, usual(\.latencyMinutes))
            }
            guard let part = score.contributor(driver.factor) else {
                return ScoreDriver(id: driver.rawValue, metric: driver.metric, value: value, typical: typical, isAvailable: false)
            }
            return ScoreDriver(id: driver.rawValue, metric: driver.metric, value: value, typical: typical,
                               effect: -Double(100 - part.score) * part.weight, weight: part.weight)
        }
        // An unknown time to fall asleep is normal with Apple Watch and no reason for a warning.
        let missing = SleepDriver.allCases.filter { $0 != .latency && score.contributor($0.factor) == nil }
        let state: ScoreState = if before.count < calibrationNights {
            .calibrating(have: before.count, need: calibrationNights)
        } else {
            missing.isEmpty ? .ready : .partial(missing: missing.map(\.rawValue))
        }
        let confidence: Confidence = !isRecorded || before.count < calibrationNights || metrics.asleepMinutes < shortNightMinutes ? .low
            : metrics.hasStages && known >= SleepNeed.personalMinimumNights ? .high : .medium
        // Serena rounds the score; the rounded number is taken over so both apps always agree.
        return ScoreResult(kind: .sleep, value: Double(score.score), state: state, drivers: drivers, confidence: confidence,
                           engine: version)
    }
}

extension SleepNap {
    init(_ nap: Nap) { self.init(start: nap.start, end: nap.end, asleepMinutes: nap.asleepMinutes) }
}

/// When to go to bed tonight, and the numbers that explain it.
public struct BedtimePlan: Codable, Equatable, Sendable {
    /// The morning the plan leads to.
    public var day: DayKey
    public var timeZoneID: String
    public var windDown: Date
    /// Be in bed with the lights out: wake-up − need − time to fall asleep, rounded down to five minutes.
    public var lightsOut: Date
    public var wake: Date
    public var hasAlarm: Bool
    public var need: SleepNeedParts
    /// Median of recent nights between 10 and 30 minutes; 15 when it isn't known.
    public var latencyMinutes: Double
    /// The balance going into the night. nil before the first night.
    public var bank: SleepBank?

    public init(day: DayKey, timeZoneID: String, windDown: Date, lightsOut: Date, wake: Date, hasAlarm: Bool,
                need: SleepNeedParts, latencyMinutes: Double, bank: SleepBank? = nil) {
        self.day = day
        self.timeZoneID = timeZoneID
        self.windDown = windDown
        self.lightsOut = lightsOut
        self.wake = wake
        self.hasAlarm = hasAlarm
        self.need = need
        self.latencyMinutes = latencyMinutes
        self.bank = bank
    }

    public var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }
    public var inBedMinutes: Double { wake.timeIntervalSince(lightsOut) / 60 }
}

// MARK: - Daily values

public extension SleepNight {
    /// The night's values for the daily history, in the units of `MetricID.info`. Unknown values are left out.
    var metrics: [MetricID: Double] {
        var result: [MetricID: Double] = [
            .timeAsleep: asleepMinutes, .timeInBed: inBedMinutes, .sleepEfficiency: efficiency,
            .bedtime: Double(timing.fellAsleep), .wakeTime: Double(timing.wokeUp),
            .sleepNeed: Double(need.totalMinutes), .sleepBank: bank.balanceHours,
        ]
        if !knowsTimeInBed { (result[.timeInBed], result[.sleepEfficiency]) = (nil, nil) }
        result[.sleepScore] = score.value
        result[.sleepLatency] = latencyMinutes
        result[.awakeMinutes] = awakeMinutes
        result[.awakenings] = awakenings.map(Double.init)
        result[.remMinutes] = stages?.remMinutes
        result[.deepMinutes] = stages?.deepMinutes
        result[.coreMinutes] = stages?.coreMinutes
        result[.heartRateDip] = heartRateDip
        // Below zero means "less regular than chance", which a percent scale can't show.
        result[.sleepRegularity] = regularity.index.map { max(0, $0) }
        return result
    }
}

public extension SleepEngine {
    /// The nap minutes of a day for the daily history. Naps belong to the day they were taken on, not to a night.
    static func metrics(naps: [SleepNap]) -> [MetricID: Double] {
        naps.isEmpty ? [:] : [.napMinutes: naps.reduce(0) { $0 + $1.asleepMinutes }]
    }
}
