import Foundation
import HeraBase
internal import SerenaCore

/// A stretch of one stage in the night's chart. No overlaps, in time order.
public struct SleepSpan: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var stage: SleepStageKind

    public init(start: Date, end: Date, stage: SleepStageKind) {
        self.start = start
        self.end = end
        self.stage = stage
    }

    public var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }

    public var isAsleep: Bool { stage != .awake && stage != .inBed }
}

/// A sleep that ended between 12:00 and 18:00, or a short one apart from the night. It is never the night, but it counts
/// as sleep.
public struct SleepNap: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var asleepMinutes: Double

    public init(start: Date, end: Date, asleepMinutes: Double) {
        self.start = start
        self.end = end
        self.asleepMinutes = asleepMinutes
    }
}

/// Minutes per stage and where they usually lie. Missing for sources that only know "asleep".
public struct SleepStages: Codable, Equatable, Sendable {
    public var deepMinutes: Double
    public var remMinutes: Double
    public var coreMinutes: Double
    /// Healthy shares of the staged sleep in percent. The score judges against the same two ranges.
    public var healthyDeep: ClosedRange<Double>
    public var healthyREM: ClosedRange<Double>
    /// From falling asleep to the first REM sleep.
    public var minutesToREM: Double?

    public init(deepMinutes: Double, remMinutes: Double, coreMinutes: Double, healthyDeep: ClosedRange<Double>,
                healthyREM: ClosedRange<Double>, minutesToREM: Double? = nil) {
        self.deepMinutes = deepMinutes
        self.remMinutes = remMinutes
        self.coreMinutes = coreMinutes
        self.healthyDeep = healthyDeep
        self.healthyREM = healthyREM
        self.minutesToREM = minutesToREM
    }

    public var stagedMinutes: Double { deepMinutes + remMinutes + coreMinutes }

    /// What is left for core sleep when deep and REM sleep are in their ranges.
    public var healthyCore: ClosedRange<Double> {
        let low = max(0, 100 - healthyDeep.upperBound - healthyREM.upperBound)
        return low...max(low, 100 - healthyDeep.lowerBound - healthyREM.lowerBound)
    }

    /// Percent of the staged sleep; nil for stages without a share.
    public func share(of stage: SleepStageKind) -> Double? {
        guard stagedMinutes > 0 else { return nil }
        switch stage {
        case .deep: return deepMinutes / stagedMinutes * 100
        case .rem: return remMinutes / stagedMinutes * 100
        case .core: return coreMinutes / stagedMinutes * 100
        case .inBed, .awake, .unspecified: return nil
        }
    }

    public func healthyRange(of stage: SleepStageKind) -> ClosedRange<Double>? {
        switch stage {
        case .deep: healthyDeep
        case .rem: healthyREM
        case .core: healthyCore
        case .inBed, .awake, .unspecified: nil
        }
    }
}

/// How much sleep a night asks for, in parts that add up: base + training + payback − naps.
public struct SleepNeedParts: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case base, training, payback, naps
        /// Training, debt and naps in one, when only Serena knows how they add up.
        case rest
    }

    public struct Part: Equatable, Sendable, Identifiable {
        public var kind: Kind
        /// Naps are negative.
        public var minutes: Int

        public init(kind: Kind, minutes: Int) {
            self.kind = kind
            self.minutes = minutes
        }

        public var id: String { kind.rawValue }
    }

    /// The goal, or a blend of the goal and what the body takes on free days.
    public var baseMinutes: Int
    public var trainingMinutes: Int
    /// A small share of the sleep debt.
    public var paybackMinutes: Int
    /// Positive; it is taken away.
    public var napMinutes: Int
    public var goalMinutes: Int
    /// Median sleep on free days without an alarm. nil until there is enough of it.
    public var freeDayMinutes: Int?
    /// Share of `freeDayMinutes` in the base, 0…0.7.
    public var freeDayWeight: Double
    public var freeNights: Int
    /// Nights with data in the 90 days before.
    public var nightsOfData: Int
    /// The training part comes from exercise minutes, otherwise from active energy.
    public var trainingFromExercise: Bool
    /// Serena's numbers. She only says the base and the total; the rest between them is in payback or naps.
    public var isSerenas: Bool?

    public init(baseMinutes: Int, trainingMinutes: Int = 0, paybackMinutes: Int = 0, napMinutes: Int = 0, goalMinutes: Int,
                freeDayMinutes: Int? = nil, freeDayWeight: Double = 0, freeNights: Int = 0, nightsOfData: Int = 0,
                trainingFromExercise: Bool = true) {
        self.baseMinutes = baseMinutes
        self.trainingMinutes = trainingMinutes
        self.paybackMinutes = paybackMinutes
        self.napMinutes = napMinutes
        self.goalMinutes = goalMinutes
        self.freeDayMinutes = freeDayMinutes
        self.freeDayWeight = freeDayWeight
        self.freeNights = freeNights
        self.nightsOfData = nightsOfData
        self.trainingFromExercise = trainingFromExercise
    }

    public var totalMinutes: Int { baseMinutes + trainingMinutes + paybackMinutes - napMinutes }

    /// The base and every part that isn't zero, in the order they are added.
    public var parts: [Part] {
        if isSerenas == true { return [Part(kind: .base, minutes: baseMinutes), Part(kind: .rest, minutes: paybackMinutes - napMinutes)].filter { $0.minutes != 0 } }
        return [Part(kind: .base, minutes: baseMinutes), Part(kind: .training, minutes: trainingMinutes),
         Part(kind: .payback, minutes: paybackMinutes), Part(kind: .naps, minutes: -napMinutes)]
            .filter { $0.kind == .base || $0.minutes != 0 }
    }

    init(_ need: SleepNeed) {
        self.init(baseMinutes: need.base.minutes, trainingMinutes: need.strainMinutes, paybackMinutes: need.debtPaybackMinutes,
                  napMinutes: need.napMinutes, goalMinutes: need.base.goalMinutes, freeDayMinutes: need.base.personalMinutes,
                  freeDayWeight: need.base.personalWeight, freeNights: need.base.freeNights,
                  nightsOfData: need.base.nightsOfData, trainingFromExercise: need.strainFromExercise)
    }
}

/// The balance of the last 14 nights. Newer nights weigh more, sleep can't be stored in advance, and one long
/// night pays back at most two hours.
public struct SleepBank: Codable, Equatable, Sendable {
    public enum Level: String, Codable, CaseIterable, Sendable {
        case surplus, balanced, low, moderate, high
    }

    public struct Night: Codable, Equatable, Sendable, Identifiable {
        public var day: DayKey
        /// Night and naps together.
        public var sleptMinutes: Double
        /// Slept minus need.
        public var balanceMinutes: Double
        /// 1 for the last night down to 0.25.
        public var weight: Double
        public var debtAfterMinutes: Double

        public init(day: DayKey, sleptMinutes: Double, balanceMinutes: Double, weight: Double,
                    debtAfterMinutes: Double) {
            self.day = day
            self.sleptMinutes = sleptMinutes
            self.balanceMinutes = balanceMinutes
            self.weight = weight
            self.debtAfterMinutes = debtAfterMinutes
        }

        public var id: DayKey { day }
    }

    /// Below zero: debt. Above zero: a little extra from the last three nights, at most two hours.
    public var balanceMinutes: Double
    /// Never below zero.
    public var debtMinutes: Double
    /// What each night was measured against: the base need, so a hard training day doesn't create debt afterwards.
    public var needMinutes: Double
    /// The nights with data, oldest first. Nights without data count neither as sleep nor as debt.
    public var nights: [Night]

    public init(balanceMinutes: Double, debtMinutes: Double, needMinutes: Double, nights: [Night]) {
        self.balanceMinutes = balanceMinutes
        self.debtMinutes = debtMinutes
        self.needMinutes = needMinutes
        self.nights = nights
    }

    public var debtHours: Double { debtMinutes / 60 }
    public var balanceHours: Double { balanceMinutes / 60 }

    /// Serena's lines: up to 2 hours is little debt, more than 5 hours is a lot. A quarter of an hour counts as nothing.
    public var level: Level {
        // In whole minutes, as people read it: "2h" is never "less than 2 h".
        let balance = balanceMinutes.rounded(), debt = debtMinutes.rounded()
        if balance >= SleepTrends.balancedMinutes { return .surplus }
        if debt < SleepTrends.balancedMinutes { return .balanced }
        switch SleepDebt.Level(minutes: debt) {
        case .low: return .low
        case .moderate: return .moderate
        case .high: return .high
        }
    }

    /// nil without a single night.
    init?(_ debt: SleepDebt, day: DayKey) {
        guard let balance = SleepTrends.bank(NightAnalysis(wakeDay: day.text, debt: debt)) else { return nil }
        balanceMinutes = balance
        debtMinutes = debt.minutes
        needMinutes = debt.needMinutes
        nights = debt.nights.compactMap { night in
            DayKey(night.wakeDay).map {
                Night(day: $0, sleptMinutes: night.sleptMinutes, balanceMinutes: night.balanceMinutes, weight: night.weight,
                      debtAfterMinutes: night.debtAfterMinutes)
            }
        }
    }
}

/// How alike the days are: the share of moments with the same state (asleep or awake) as 24 hours before, scaled so
/// that 100 is the same every day and 0 is chance (Phillips 2017). Naps count as sleep, days without a night are left out.
public struct SleepRhythm: Codable, Equatable, Sendable {
    public enum Level: String, Codable, CaseIterable, Sendable {
        case veryRegular, regular, somewhatIrregular, irregular
    }

    /// The last 14 days, the number people see. nil with fewer than five pairs of days in a row.
    public var index: Double?
    /// The last 28 days, the steadier number Biological Age uses.
    public var monthIndex: Double?
    /// Pairs of days in a row behind `index`.
    public var dayPairs: Int
    /// The same for `monthIndex`. nil in nights that were stored before Hera kept it.
    public var monthPairs: Int?
    /// Usual spread (standard deviation) of falling asleep and waking up over 14 days, in minutes.
    public var bedtimeSpread: Double?
    public var wakeSpread: Double?

    public init(index: Double? = nil, monthIndex: Double? = nil, dayPairs: Int = 0, monthPairs: Int? = nil,
                bedtimeSpread: Double? = nil, wakeSpread: Double? = nil) {
        self.index = index
        self.monthIndex = monthIndex
        self.dayPairs = dayPairs
        self.monthPairs = monthPairs
        self.bedtimeSpread = bedtimeSpread
        self.wakeSpread = wakeSpread
    }

    public static let neededDayPairs = SleepRegularity.minimumDayPairs

    /// Bands of the UK Biobank distribution: 74…86 is the middle half, 81 the median (Windred 2024).
    public var level: Level? {
        guard let index else { return nil }
        switch RegularityLabel(sri: index) {
        case .veryRegular: return .veryRegular
        case .regular: return .regular
        case .somewhatIrregular: return .somewhatIrregular
        case .irregular, .notEnoughData: return .irregular
        }
    }
}

/// The night on the clock, in minutes from the midnight that starts the wake-up day (−30 = 23:30 the evening before).
public struct SleepTiming: Codable, Equatable, Sendable {
    public var lightsOut: Int
    public var fellAsleep: Int
    public var wokeUp: Int
    /// Middle between falling asleep and waking up.
    public var middle: Int
    /// The average middle of the 14 days before, minutes after midnight. nil in the first three nights.
    public var usualMiddle: Int?
    /// The average time of waking up of the same 14 days.
    public var usualWake: Int?
    /// The planned lights out. nil while the week is only a suggestion: nobody is measured against a plan they never made.
    public var targetBedtime: Int?

    public init(lightsOut: Int, fellAsleep: Int, wokeUp: Int, middle: Int, usualMiddle: Int? = nil, usualWake: Int? = nil,
                targetBedtime: Int? = nil) {
        self.lightsOut = lightsOut
        self.fellAsleep = fellAsleep
        self.wokeUp = wokeUp
        self.middle = middle
        self.usualMiddle = usualMiddle
        self.usualWake = usualWake
        self.targetBedtime = targetBedtime
    }

    /// Later (+) or earlier (−) than usual.
    public var shift: Int? { usualMiddle.map { ClockMinutes.signedDifference(middle, $0) } }
    /// Woke up later (+) or earlier (−) than usual.
    public var wakeShift: Int? { usualWake.map { ClockMinutes.signedDifference(wokeUp, $0) } }
    /// After (+) or before (−) the planned bedtime.
    public var late: Int? { targetBedtime.map { ClockMinutes.signedDifference(lightsOut, $0) } }
}

/// One main sleep with everything Hera shows about it. It belongs to the day of waking up. Holds codes and numbers only.
public struct SleepNight: Codable, Equatable, Sendable, Identifiable {
    public var day: DayKey
    public var timeZoneID: String
    /// "Apple Watch". nil when the night comes only from entered times.
    public var sourceName: String?
    /// Other devices and apps that recorded sleep in the same night. Never added together.
    public var otherSourceNames: [String]
    /// Lights out or getting up came from entered times (`SleepNote`).
    public var usesNote: Bool

    /// The night's chart: sleep stages and time awake.
    public var spans: [SleepSpan]
    public var inBedStart: Date
    public var inBedEnd: Date
    public var fellAsleep: Date
    public var wokeUp: Date

    public var asleepMinutes: Double
    /// Only worth showing when `knowsTimeInBed`.
    public var inBedMinutes: Double
    /// Percent of the time in bed, and like it.
    public var efficiency: Double
    /// nil when nobody knows when the lights went out, which is normal with Apple Watch alone.
    public var latencyMinutes: Double?
    /// Awake between falling asleep and the last waking up. nil when the source wrote one block of sleep and nothing else:
    /// then nobody knows about breaks, and that isn't the same as sleeping through.
    public var awakeMinutes: Double?
    /// Times awake for at least two minutes. nil like `awakeMinutes`, and when the time awake was entered as one number.
    public var awakenings: Int?
    /// nil like `awakenings`.
    public var longestStretchMinutes: Double?
    public var stages: SleepStages?
    /// How far the heart rate drops asleep compared with the day before, in percent.
    public var heartRateDip: Double?

    /// Naps of the day before. They count together with this night.
    public var napsBefore: [SleepNap]
    public var need: SleepNeedParts
    public var bank: SleepBank
    public var regularity: SleepRhythm
    public var timing: SleepTiming
    public var score: ScoreResult
    /// nil when the numbers are Hera's own.
    public var serena: SerenaMark?

    public init(day: DayKey, timeZoneID: String, sourceName: String? = nil, otherSourceNames: [String],
                usesNote: Bool, spans: [SleepSpan], inBedStart: Date, inBedEnd: Date, fellAsleep: Date, wokeUp: Date,
                asleepMinutes: Double, inBedMinutes: Double, efficiency: Double, latencyMinutes: Double? = nil,
                awakeMinutes: Double? = nil, awakenings: Int? = nil, longestStretchMinutes: Double? = nil, stages: SleepStages? = nil,
                heartRateDip: Double? = nil, napsBefore: [SleepNap], need: SleepNeedParts, bank: SleepBank,
                regularity: SleepRhythm, timing: SleepTiming, score: ScoreResult) {
        self.day = day
        self.timeZoneID = timeZoneID
        self.sourceName = sourceName
        self.otherSourceNames = otherSourceNames
        self.usesNote = usesNote
        self.spans = spans
        self.inBedStart = inBedStart
        self.inBedEnd = inBedEnd
        self.fellAsleep = fellAsleep
        self.wokeUp = wokeUp
        self.asleepMinutes = asleepMinutes
        self.inBedMinutes = inBedMinutes
        self.efficiency = efficiency
        self.latencyMinutes = latencyMinutes
        self.awakeMinutes = awakeMinutes
        self.awakenings = awakenings
        self.longestStretchMinutes = longestStretchMinutes
        self.stages = stages
        self.heartRateDip = heartRateDip
        self.napsBefore = napsBefore
        self.need = need
        self.bank = bank
        self.regularity = regularity
        self.timing = timing
        self.score = score
    }

    public var id: DayKey { day }
    public var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }

    /// Whether anybody measured the time in bed. One block of sleep with nothing around it says nothing about it (it would always come to
    /// 100 percent asleep), and Serena alone doesn't tell.
    public var knowsTimeInBed: Bool { serena?.isAlone != true && (awakeMinutes != nil || inBedMinutes > asleepMinutes) }

    /// The moments asleep in the main sleep, without gaps between touching stages. Recovery and Stress read these.
    public var asleepIntervals: [DateInterval] {
        var result: [DateInterval] = []
        for span in spans where span.isAsleep && span.end > span.start {
            if let last = result.last, span.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, span.end))
            } else {
                result.append(DateInterval(start: span.start, end: span.end))
            }
        }
        return result
    }

    /// When the person really went to sleep. Serena puts all sleep from 18:00 to noon into one night, so `fellAsleep` can be a doze
    /// in front of the television hours before. Here the longest stretch of sleep counts (breaks under an hour belong to it), and
    /// one before it when that had 90 minutes or more, began after 20:00 and ended less than three hours earlier (sleep research,
    /// section 4). nil with less than two hours of sleep: then the real night wasn't recorded or is still ahead.
    public var mainSleepStart: Date? {
        var stretches: [(start: Date, end: Date, minutes: Double)] = []
        for part in asleepIntervals {
            if let last = stretches.last, part.start.timeIntervalSince(last.end) < 3_600 {
                stretches[stretches.count - 1] = (last.start, part.end, last.minutes + part.duration / 60)
            } else {
                stretches.append((part.start, part.end, part.duration / 60))
            }
        }
        guard var first = stretches.indices.max(by: { stretches[$0].minutes < stretches[$1].minutes }) else { return nil }
        while first > 0 {
            let before = stretches[first - 1], began = ClockTime(before.start, timeZone: timeZone).minutes
            guard before.minutes >= 90, began >= 20 * 60 || began < 11 * 60,
                  stretches[first].start.timeIntervalSince(before.end) < 3 * 3_600 else { break }
            first -= 1
        }
        guard stretches[first...].reduce(0, { $0 + $1.minutes }) >= 120 else { return nil }
        // An entered time can differ from the recorded one.
        return first == 0 ? fellAsleep : stretches[first].start
    }

    public func driver(_ id: SleepDriver) -> ScoreDriver? { score.drivers.first { $0.id == id.rawValue } }
}

/// The five parts of the score. The raw value is the `ScoreDriver.id`.
public enum SleepDriver: String, Codable, CaseIterable, Sendable, Identifiable {
    case duration, continuity, timing, depth, latency

    public var id: String { rawValue }

    /// Points of 100 when every part is known.
    public var weight: Double { factor.weight }

    /// The same for a night that Serena rated with an earlier formula and that is no longer in her file.
    func weight(formula: Int) -> Double {
        guard formula < 3 else { return weight }
        return switch self {
        case .duration: 40
        case .continuity, .timing: 25
        case .depth, .latency: 5
        }
    }

    /// The metric that opens when the row is tapped.
    public var metric: MetricID {
        switch self {
        case .duration: .timeAsleep
        case .continuity: .sleepEfficiency
        case .timing: .bedtime
        case .depth: .deepMinutes
        case .latency: .sleepLatency
        }
    }

    var factor: SleepScore.Factor {
        switch self {
        case .duration: .duration
        case .continuity: .continuity
        case .timing: .timing
        case .depth: .depth
        case .latency: .latency
        }
    }
}
