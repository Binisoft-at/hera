import Foundation
import HeraBase

/// Stress from heart rate and HRV against the person's own awake-and-still reference, in quarter hours.
public enum StressEngine {
    public static let version = "stress.v1"
    /// More than two days can't belong to one day; protects against absurd windows.
    private static let maximumBins = 192

    /// Stress of one day.
    /// - Parameters:
    ///   - sources: the days of Apple Health data the window touches, normally the day before and the day itself, and the
    ///     next day when the person went to bed after midnight.
    ///   - asleep: all asleep intervals in the window, naps included.
    ///   - mindful: sessions that are not in the health data already. Overlaps count once.
    ///   - hrvKind: `RecoveryEngine.daytimeHRVKind` of this day; nil = heart rate only.
    ///   - history: earlier days, for the reference. The day itself and later ones are ignored.
    public static func day(_ day: DayKey, window: DayWindow, sources: [StressSource], asleep: [DateInterval],
                           mindful: [DateInterval] = [], hrvKind: HRVKind?, history: [DayKey: StressDay]) -> StressDay {
        let reference = reference(for: day, history: history, hrvKind: hrvKind)
        let known = referenceDays(for: day, history: history).count
        let measured = measure(window: window, sources: sources, asleep: asleep, mindful: mindful, hrvKind: hrvKind)
        return summarize(day: day, window: window, measured: measured, reference: reference, referenceDays: known,
                         usualSleep: reference == nil ? nil : usualSleepStress(before: day, history: history))
    }

    /// The personal reference of a day; nil with fewer than three usable days in the last 60.
    public static func reference(for day: DayKey, history: [DayKey: StressDay], hrvKind: HRVKind?) -> StressReference? {
        typealias C = ReadinessConstants.Stress
        let days = referenceDays(for: day, history: history)
        guard days.count >= C.minimumReferenceDays, let heartRate = Stats.median(days.map(\.heartRate)) else { return nil }
        var result = StressReference(days: days.count, heartRate: heartRate,
                                     heartRateSD: spread(days.map(\.heartRateSpread), prior: C.heartRateSD))
        let hrv = days.compactMap { $0.hrv.first { $0.kind == hrvKind && $0.bins >= C.minimumHRVBins } }
        result.hrvDays = hrv.count
        if hrv.count >= C.minimumReferenceDays {
            result.hrvKind = hrvKind
            result.hrv = Stats.median(hrv.map(\.median))
            result.hrvSD = spread(hrv.map(\.spread), prior: C.hrvSD)
        }
        return result
    }

    private static func referenceDays(for day: DayKey, history: [DayKey: StressDay]) -> [StillStats] {
        DayKey.range(day - ReadinessConstants.Baseline.windowDays, day - 1).compactMap { history[$0]?.still }
            .filter { $0.bins >= ReadinessConstants.Stress.minimumBins }
    }

    private static func usualSleepStress(before day: DayKey, history: [DayKey: StressDay]) -> Double? {
        Stats.median(DayKey.range(day - ReadinessConstants.Baseline.windowDays, day - 1).compactMap { history[$0]?.sleepStress })
    }

    /// The typical spread within a day, leaning on the general one while there are few days.
    private static func spread(_ daily: [Double], prior: Double) -> Double {
        let weight = ReadinessConstants.Baseline.priorNights, n = Double(daily.count)
        let own = Stats.median(daily) ?? 0
        return ((weight * prior * prior + n * own * own) / (weight + n)).squareRoot()
    }

    // MARK: One quarter hour

    struct Arousal: Equatable {
        /// 0…100.
        var value: Double
        /// Points against sitting quietly (25), split by what they came from. Together `value` − 25.
        var fromHeartRate: Double
        var fromHRV: Double
        /// Distance from usual in personal SDs, before the ends are cut.
        var level: Double
    }

    /// `hrv` in ms. Used only when the reference has HRV of its own.
    static func arousal(heartRate: Double, hrv: Double?, reference: StressReference) -> Arousal? {
        typealias C = ReadinessConstants.Stress
        guard heartRate.isFinite, reference.heartRateSD > 0 else { return nil }
        var heartPart = (heartRate - reference.heartRate) / reference.heartRateSD
        var hrvPart = 0.0
        if let hrv, hrv > 0, let usual = reference.hrv, let sd = reference.hrvSD, sd > 0 {
            heartPart *= C.heartRateShare
            hrvPart = -C.hrvShare * (log(hrv) - usual) / sd
        }
        let level = heartPart + hrvPart
        guard level.isFinite else { return nil }
        let value = 100 / (1 + pow(C.base, 1 - Stats.clamp(level, C.lowest, C.highest)))
        // Near zero the curve is a straight line; its slope there replaces 0 / 0.
        let perUnit = abs(level) > 1e-6 ? (value - C.quiet) / level : C.quiet * (100 - C.quiet) / 100 * log(C.base)
        return Arousal(value: value, fromHeartRate: heartPart * perUnit, fromHRV: hrvPart * perUnit, level: level)
    }

    // MARK: From minutes to quarter hours

    struct Measured {
        var bins: [StressBin] = []
        var still: StillStats?
        var mindful: [DateInterval] = []
    }

    static func measure(window: DayWindow, sources: [StressSource], asleep: [DateInterval], mindful: [DateInterval],
                        hrvKind: HRVKind?) -> Measured {
        typealias C = ReadinessConstants.Stress
        let start = TimeGrid.quarter(window.start)
        let count = TimeGrid.index((window.end.timeIntervalSince(start) / TimeGrid.binSeconds).rounded(), limit: maximumBins)
        guard count > 0 else { return Measured() }
        let end = start.addingTimeInterval(Double(count) * TimeGrid.binSeconds)
        let minutes = count * C.binMinutes

        var heartRate = [Double?](repeating: nil, count: minutes)
        var isRest = [Bool](repeating: true, count: minutes)
        var motion = [Double?](repeating: nil, count: minutes), steps = [Double](repeating: 0, count: minutes)
        for source in sources {
            let shift = (source.health.start.timeIntervalSince(start) / 60).rounded()
            guard abs(shift) < 100_000 else { continue }
            let offset = Int(shift)
            for minute in max(0, -offset)..<max(0, -offset, min(source.health.minuteCount, minutes - offset)) {
                let target = minute + offset
                if let rate = ReadinessConstants.Plausible.heartRate.plausible(source.health.heartRate[minute]) {
                    heartRate[target] = rate
                }
                if source.restMask.indices.contains(minute) { isRest[target] = source.restMask[minute] }
                motion[target] = source.health.motion[minute]
                steps[target] = max(source.health.steps[minute] ?? 0, 0)
            }
        }
        let isAsleep = TimeGrid.minuteMask(start: start, count: minutes, intervals: asleep)
        // Slow walking is too little for Strain, but a pulse from it says nothing about stress. The watch marks a reading as
        // "still" after five quiet minutes; without a mark the same five minutes must be free of steps.
        let isStill = (0..<minutes).map { minute in
            guard isRest[minute], !isAsleep[minute] else { return false }
            if let mark = motion[minute] { return mark < 0.5 }
            return steps[max(0, minute - C.stillMinutes)...minute].allSatisfy { $0 == 0 }
        }
        let workouts = sources.flatMap { source in
            source.health.workouts.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) } + source.training
        }
        let mindful = TimeGrid.merged(sources.flatMap { $0.health.mindful } + mindful)
        let hrv = hrvReadings(sources: sources, start: start, binCount: count, isAsleep: isAsleep, isStill: isStill, mindful: mindful)

        var bins: [StressBin] = []
        bins.reserveCapacity(count)
        for index in 0..<count {
            let span = index * C.binMinutes..<(index + 1) * C.binMinutes
            let binStart = start.addingTimeInterval(Double(index) * TimeGrid.binSeconds)
            let binEnd = binStart.addingTimeInterval(TimeGrid.binSeconds)
            var bin = StressBin(start: binStart, kind: .noData)
            bin.mindfulMinutes = min(Double(C.binMinutes), mindful.reduce(0) { $0 + TimeGrid.overlap($1, binStart, binEnd) } / 60)
            if span.lazy.filter({ isAsleep[$0] }).count >= C.majorityMinutes {
                bin.kind = .asleep
                bin.heartRate = Stats.median(span.filter { isAsleep[$0] && isRest[$0] }.compactMap { heartRate[$0] })
            } else if span.lazy.filter({ !isRest[$0] }).count >= C.majorityMinutes || workouts.contains(where: {
                $0.start < binEnd && $0.end.addingTimeInterval(C.cooldownMinutes * 60) > binStart
            }) {
                bin.kind = .activity
            } else if let rate = Stats.median(span.filter { isStill[$0] }.compactMap({ heartRate[$0] })) {
                bin.kind = .still
                bin.heartRate = rate
            }
            bins.append(bin)
        }
        let byKind = hrv.mapValues { readings in bins.indices.map { binHRV($0, bins: bins, readings: readings) } }
        if let hrvKind, let values = byKind[hrvKind] {
            for index in bins.indices { bins[index].hrv = values[index].map { exp($0) } }
        }
        return Measured(bins: bins, still: stillStats(bins, hrv: byKind),
                        mindful: mindful.filter { $0.end > start && $0.start < end })
    }

    private struct HRVReadings {
        var asleep: [[(minute: Double, value: Double)]]
        var still: [[(minute: Double, value: Double)]]
    }

    /// ln(ms) by kind and quarter hour, awake readings only from still minutes.
    private static func hrvReadings(sources: [StressSource], start: Date, binCount: Int, isAsleep: [Bool], isStill: [Bool],
                                    mindful: [DateInterval]) -> [HRVKind: HRVReadings] {
        let binMinutes = ReadinessConstants.Stress.binMinutes
        var result: [HRVKind: HRVReadings] = [:]
        for sample in sources.flatMap(\.health.hrv) {
            let minute = sample.date.timeIntervalSince(start) / 60
            guard minute >= 0, minute < Double(binCount * binMinutes), !TimeGrid.contains(mindful, sample.date),
                  let value = ReadinessConstants.Plausible.hrv.plausible(sample.milliseconds) else { continue }
            let index = Int(minute)
            guard isAsleep[index] || isStill[index] else { continue }
            let empty = [[(minute: Double, value: Double)]](repeating: [], count: binCount)
            if isAsleep[index] {
                result[sample.kind, default: HRVReadings(asleep: empty, still: empty)].asleep[index / binMinutes].append((minute, log(value)))
            } else {
                result[sample.kind, default: HRVReadings(asleep: empty, still: empty)].still[index / binMinutes].append((minute, log(value)))
            }
        }
        return result
    }

    /// Median ln(ms) of the readings within 15 minutes of the bin's middle. None during a mindful session: paced breathing
    /// raises HRV without the body being calmer in the same sense.
    private static func binHRV(_ index: Int, bins: [StressBin], readings: HRVReadings) -> Double? {
        typealias C = ReadinessConstants.Stress
        let bin = bins[index]
        guard bin.mindfulMinutes == 0, bin.kind == .asleep || bin.kind == .still else { return nil }
        let source = bin.kind == .asleep ? readings.asleep : readings.still
        let middle = (Double(index) + 0.5) * Double(C.binMinutes)
        let near = source[max(0, index - 1)...min(source.count - 1, index + 1)].joined()
        return Stats.median(near.filter { abs($0.minute - middle) <= C.hrvReachMinutes }.map(\.value))
    }

    private static func stillStats(_ bins: [StressBin], hrv: [HRVKind: [Double?]]) -> StillStats? {
        typealias C = ReadinessConstants.Stress
        let rates = bins.filter { $0.kind == .still }.compactMap(\.heartRate)
        guard rates.count >= C.minimumBins, let median = Stats.median(rates), let mad = Stats.mad(rates) else { return nil }
        let factor = ReadinessConstants.Baseline.madFactor
        let byKind = HRVKind.allCases.compactMap { kind -> StillStats.HRV? in
            guard let all = hrv[kind] else { return nil }
            let values = zip(bins, all).compactMap { $0.kind == .still ? $1 : nil }
            guard values.count >= C.minimumHRVBins, let median = Stats.median(values), let mad = Stats.mad(values) else { return nil }
            return StillStats.HRV(kind: kind, bins: values.count, median: median, spread: factor * mad)
        }
        return StillStats(bins: rates.count, heartRate: median, heartRateSpread: factor * mad, hrv: byKind)
    }

    // MARK: From quarter hours to the day

    static func summarize(day: DayKey, window: DayWindow, measured: Measured, reference: StressReference?, referenceDays: Int,
                          usualSleep: Double? = nil) -> StressDay {
        typealias C = ReadinessConstants.Stress
        var bins = measured.bins
        var fromHeartRate = 0.0, fromHRV = 0.0, fromSleep = 0.0, hrvBins = 0
        for index in bins.indices {
            guard let reference, let rate = bins[index].heartRate,
                  let arousal = arousal(heartRate: rate, hrv: bins[index].hrv, reference: reference) else { continue }
            bins[index].value = arousal.value
            if bins[index].kind == .asleep {
                fromSleep += arousal.value - C.quiet
            } else {
                fromHeartRate += arousal.fromHeartRate
                fromHRV += arousal.fromHRV
                if bins[index].hrv != nil, reference.hrv != nil { hrvBins += 1 }
            }
        }
        let still = bins.filter { $0.kind == .still && $0.value != nil }
        let asleep = bins.filter { $0.kind == .asleep && $0.value != nil }
        let scored = bins.filter { $0.value != nil }
        let daytime = still.count >= C.minimumBins ? Stats.mean(still.compactMap(\.value)) : nil
        let sleep = asleep.count >= C.minimumBins ? Stats.mean(asleep.compactMap(\.value)) : nil
        let point = { (bin: StressBin?) in bin.flatMap { bin in bin.value.map { StressPoint(date: bin.start, value: $0) } } }
        let isMeasured = { (bin: StressBin) in bin.heartRate != nil && bin.kind != .activity }
        let awake = bins.filter { $0.kind == .still || $0.kind == .noData }

        var result = StressDay(day: day, window: window, bins: bins, score: .missing(.stress, .noHeartRate, engine: version))
        result.daytimeStress = daytime
        result.sleepStress = sleep
        result.highest = point(scored.max { ($0.value ?? 0) < ($1.value ?? 0) })
        result.lowest = point(scored.min { ($0.value ?? 0) < ($1.value ?? 0) })
        // The end of the line in the chart, so "now" is the same number everywhere.
        let line = result.line
        result.latest = line.lastIndex { $0 != nil }.flatMap { index in line[index].map { StressPoint(date: bins[index].start, value: $0) } }
        let bands = Dictionary(grouping: still.compactMap(\.value), by: LevelBand.init).mapValues { $0.count * C.binMinutes }
        result.lowMinutes = bands[.low] ?? 0
        result.mediumMinutes = bands[.medium] ?? 0
        result.highMinutes = bands[.high] ?? 0
        result.measuredMinutes = bins.lazy.filter(isMeasured).count * C.binMinutes
        result.possibleMinutes = bins.lazy.filter { $0.kind != .activity }.count * C.binMinutes
        result.coverage = awake.isEmpty ? 0 : Double(awake.lazy.filter(isMeasured).count) / Double(awake.count)
        result.mindfulMinutes = bins.reduce(0) { $0 + $1.mindfulMinutes }
        result.mindfulEffects = measured.mindful.compactMap { mindfulEffect($0, bins: bins) }
        result.still = measured.still
        result.reference = reference
        result.referenceDays = referenceDays
        result.gap = result.measuredMinutes == 0 ? .noHeartRate : reference == nil ? .noReference
            : daytime == nil ? .fewQuietBins : sleep == nil ? .fewSleepBins : nil

        let total = result.gap == nil ? Stats.mean(scored.compactMap(\.value)) : nil
        let count = Double(scored.count)
        var drivers: [ScoreDriver] = []
        if total != nil, let reference {
            let sleepShare = Double(asleep.count) / count, hrvShare = Double(hrvBins) * C.hrvShare / count
            let rates = still.compactMap(\.heartRate), hrvs = still.compactMap(\.hrv)
            drivers = [
                ScoreDriver(id: StressDriver.sleep.rawValue, metric: .sleepStress, value: sleep, typical: usualSleep,
                            effect: fromSleep / count, weight: sleepShare),
                ScoreDriver(id: StressDriver.heartRate.rawValue, metric: .daytimeHeartRate, value: Stats.median(rates),
                            typical: reference.heartRate, effect: fromHeartRate / count, weight: 1 - sleepShare - hrvShare),
                ScoreDriver(id: StressDriver.hrv.rawValue, metric: .hrv, value: hrvBins > 0 ? Stats.median(hrvs) : nil,
                            typical: reference.hrv.map { exp($0) }, effect: fromHRV / count, weight: hrvShare,
                            isAvailable: hrvBins > 0),
            ]
        }
        let state = state(result)
        result.score = ScoreResult(kind: .stress, value: total, state: state, drivers: drivers,
                                   confidence: confidence(result), engine: version)
        return result
    }

    private static func state(_ day: StressDay) -> ScoreState {
        typealias B = ReadinessConstants.Baseline
        switch day.gap {
        case .noHeartRate: return .noData(.noHeartRate)
        case .noReference: return .tooEarly(have: day.referenceDays, need: ReadinessConstants.Stress.minimumReferenceDays)
        case .fewQuietBins: return .noData(.fewQuietHours)
        case .fewSleepBins: return .noData(.noSleep)
        case nil: break
        }
        if day.referenceDays < B.matureNights { return .calibrating(have: day.referenceDays, need: B.matureNights) }
        if day.coverage < ReadinessConstants.Stress.minimumCoverage { return .partial(missing: [StressDriver.heartRate.rawValue]) }
        return day.window.isRunning ? .provisional : .ready
    }

    /// High needs about a month of reference and most of the day measured.
    private static func confidence(_ day: StressDay) -> Confidence {
        guard day.gap == nil, day.referenceDays >= ReadinessConstants.Baseline.matureNights,
              day.coverage >= ReadinessConstants.Stress.minimumCoverage else { return .low }
        let isLong = Double(day.referenceDays) >= ReadinessConstants.Recovery.fullConfidenceNights
        return isLong && day.coverage >= ReadinessConstants.Recovery.highConfidence ? .high : .medium
    }

    /// The two whole quarter hours before the session against the two after it.
    private static func mindfulEffect(_ session: DateInterval, bins: [StressBin]) -> MindfulEffect? {
        let reach = ReadinessConstants.Stress.mindfulCompareMinutes * 60
        let before = bins.filter { $0.end <= session.start && $0.end > session.start.addingTimeInterval(-reach) }
        let after = bins.filter { $0.start >= session.end && $0.start < session.end.addingTimeInterval(reach) }
        guard let first = Stats.mean(before.compactMap(\.value)), let second = Stats.mean(after.compactMap(\.value)) else { return nil }
        return MindfulEffect(start: session.start, end: session.end, change: second - first)
    }
}
