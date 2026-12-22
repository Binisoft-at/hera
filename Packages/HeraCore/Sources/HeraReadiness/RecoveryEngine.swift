import Foundation
import HeraBase

/// The reasons behind Recovery. The raw value is the `ScoreDriver.id`.
public enum RecoveryDriver: String, Codable, CaseIterable, Sendable {
    case hrv, sleepingHeartRate
    /// Apple's resting heart rate, only when the night has no heart rate of its own.
    case restingHeartRate
    case sleep, checkIn
    /// Guards: silent inside the usual range, they only take points when clearly off.
    case respiratoryRate, wristTemperature, oxygen

    public var isGuard: Bool { self == .respiratoryRate || self == .wristTemperature || self == .oxygen }

    public var metric: MetricID? {
        switch self {
        case .hrv: .hrv
        case .sleepingHeartRate: .sleepingHeartRate
        case .restingHeartRate: .restingHeartRate
        case .sleep: .sleepScore
        case .checkIn: nil
        case .respiratoryRate: .respiratoryRate
        case .wristTemperature: .wristTemperature
        case .oxygen: .oxygen
        }
    }
}

/// One signal next to what is usual for the person. Kept with the score, so an old score can always be explained.
public struct SignalReading: Codable, Equatable, Sendable {
    /// In the signal's own scale: ln(ms) for HRV, else the metric's unit.
    public var value: Double
    public var baseline: PersonalBaseline
    /// Last night in personal SDs.
    public var z: Double?
    /// The last seven days in half SDs.
    public var weekZ: Double?

    public init(value: Double, baseline: PersonalBaseline, z: Double?, weekZ: Double? = nil) {
        self.value = value
        self.baseline = baseline
        self.z = z
        self.weekZ = weekZ
    }
}

/// Recovery of one morning, with everything needed to explain it later.
public struct RecoveryDay: Codable, Equatable, Sendable {
    public var day: DayKey
    /// 0…100; drivers add up to the distance from a normal day (60).
    public var score: ScoreResult
    /// 0…1, the number behind `score.confidence`.
    public var certainty: Double
    /// The way of measuring HRV that was compared. nil without a reading in the night.
    public var hrvKind: HRVKind?
    public var hrvReadings: Int
    /// 0.2…1: how much the HRV of this night can be trusted.
    public var hrvQuality: Double?
    /// HRV and heart rate were both low, so low HRV counted only half.
    public var isSaturated: Bool
    /// By driver id.
    public var readings: [String: SignalReading]

    public init(day: DayKey, score: ScoreResult, certainty: Double = 0, hrvKind: HRVKind? = nil, hrvReadings: Int = 0,
                hrvQuality: Double? = nil, isSaturated: Bool = false, readings: [String: SignalReading] = [:]) {
        self.day = day
        self.score = score
        self.certainty = certainty
        self.hrvKind = hrvKind
        self.hrvReadings = hrvReadings
        self.hrvQuality = hrvQuality
        self.isSaturated = isSaturated
        self.readings = readings
    }

    public var band: LevelBand? { score.value.map(LevelBand.init) }
    /// The check-in this score was calculated with, as the mean of its answers.
    public var checkIn: Double? { score.drivers.first { $0.id == RecoveryDriver.checkIn.rawValue }?.value }
}

/// Recovery: how last night compares with the person's own normal. One number each morning.
///
/// Yesterday's Strain is not an input: its effect already shows in HRV and heart rate, and counting it here would make
/// every comparison of Strain and Recovery circular. Sleep debt belongs to Energy.
public enum RecoveryEngine {
    public static let version = "recovery.v1"

    /// Recovery of `day`. The dictionaries hold the day itself and the days before it; later days are ignored.
    public static func day(_ day: DayKey, nights: [DayKey: NightSignals], sleepScores: [DayKey: Double],
                           checkIns: [DayKey: CheckIn] = [:]) -> RecoveryDay {
        typealias C = ReadinessConstants.Recovery
        typealias SD = ReadinessConstants.PriorSD
        guard let night = nights[day] else {
            return RecoveryDay(day: day, score: .missing(.recovery, .noSleep, engine: version))
        }
        var input = RecoveryInput()
        let kind = hrvKind(for: day, nights: nights)
        var hrvNights = 0
        if let kind, let hrv = night.hrv(kind),
           let signal = compared(day, hrv.lnMedian, SD.hrv(kind), { nights[$0]?.hrv(kind)?.lnMedian }) {
            hrvNights = signal.baseline.count
            if signal.isUsable {
                input.hrv = signal
                input.hrvReadings = hrv.readings
                input.hrvSpread = hrv.lnSpread ?? ReadinessConstants.Night.hrvSpreadInNight
            }
        }
        var rateNights = 0
        let sleeping = night.sleepingHeartRate.flatMap { rate in
            compared(day, rate, SD.sleepingHeartRate) { nights[$0]?.sleepingHeartRate }
        }
        let resting = night.sleepingHeartRate == nil ? night.restingHeartRate.flatMap { rate in
            compared(day, rate, SD.sleepingHeartRate) { nights[$0]?.restingHeartRate }
        } : nil
        if let signal = sleeping ?? resting {
            rateNights = signal.baseline.count
            if signal.isUsable {
                input.heartRate = signal
                input.usesRestingHeartRate = sleeping == nil
            }
        }
        if let score = sleepScores[day], score.isFinite {
            input.sleep = SleepInput(score: score, before: day, history: sleepScores)
        }
        if let mean = checkIns[day]?.mean {
            input.checkIn = CheckInInput(mean: mean, before: day, history: checkIns)
        }
        func guardSignal(_ value: Double?, _ priorSD: Double, _ past: (DayKey) -> Double?) -> RecoveryInput.Signal? {
            guard let value, let signal = compared(day, value, priorSD, past),
                  signal.baseline.count >= C.guardNights else { return nil }
            return signal
        }
        input.respiratoryRate = guardSignal(night.respiratoryRate, SD.respiratoryRate) { nights[$0]?.respiratoryRate }
        input.wristTemperature = guardSignal(night.wristTemperature, SD.wristTemperature) { nights[$0]?.wristTemperature }
        input.oxygen = guardSignal(night.oxygen, SD.oxygen) { nights[$0]?.oxygen }

        guard let sum = RecoverySum(input) else {
            let hasSignal = !night.hrv.isEmpty || night.sleepingHeartRate != nil || night.restingHeartRate != nil
            let known = max(hrvNights, rateNights)
            let isTooEarly = hasSignal && known < ReadinessConstants.Baseline.minimumNights
            let state: ScoreState = isTooEarly
                ? .tooEarly(have: known, need: ReadinessConstants.Baseline.minimumNights)
                : .noData(hasSignal ? .noSleep : .noHeartRate)
            return RecoveryDay(day: day, score: ScoreResult(kind: .recovery, value: nil, state: state,
                                                            confidence: .low, engine: version), hrvKind: kind)
        }
        return assemble(day: day, input: input, sum: sum, hrvKind: kind)
    }

    /// The way of measuring HRV to compare on a day: the best one with 14 nights behind it, else the one with the most.
    public static func hrvKind(for day: DayKey, nights: [DayKey: NightSignals]) -> HRVKind? {
        hrvKind(before: day, nights: nights, among: nights[day]?.hrv.map(\.kind) ?? [])
    }

    /// The same for the hours awake: a night without a reading, or without the watch, doesn't take HRV away from the day.
    public static func daytimeHRVKind(for day: DayKey, nights: [DayKey: NightSignals]) -> HRVKind? {
        hrvKind(for: day, nights: nights) ?? hrvKind(before: day, nights: nights, among: HRVKind.allCases.filter { kind in
            nights.contains { $0.key < day && $0.value.hrv(kind) != nil }
        })
    }

    private static func hrvKind(before day: DayKey, nights: [DayKey: NightSignals], among available: [HRVKind]) -> HRVKind? {
        let past = DayKey.range(day - ReadinessConstants.Baseline.windowDays, day - 1).compactMap { nights[$0] }
        let ranked = HRVKind.allCases.filter(available.contains).map { kind in
            (kind: kind, nights: past.lazy.filter { $0.hrv(kind) != nil }.count)
        }
        if let mature = ranked.first(where: { $0.nights >= ReadinessConstants.Baseline.matureNights }) { return mature.kind }
        // `ranked` runs from best to worst, so a tie goes to the better kind.
        return ranked.reduce(ranked.first) { best, next in next.nights > (best?.nights ?? -1) ? next : best }?.kind
    }

    /// May a finished score still change because night data arrived late? Until noon of the day; after that it is frozen.
    /// A saved check-in always counts.
    public static func acceptsLateData(for day: DayKey, now: Date, timeZone: TimeZone) -> Bool {
        let noon = ClockTime(minutes: ReadinessConstants.Recovery.freezeMinute).date(on: day, timeZone: timeZone)
        return now < noon
    }

    private static func compared(_ day: DayKey, _ value: Double, _ priorSD: Double,
                                 _ past: (DayKey) -> Double?) -> RecoveryInput.Signal? {
        guard value.isFinite, let baseline = PersonalBaseline.before(day, priorSD: priorSD, value: past) else { return nil }
        let week = (day - (ReadinessConstants.Baseline.weekDays - 1)).number..<day.number
        return RecoveryInput.Signal(value: value, baseline: baseline,
                                    week: week.compactMap { past(DayKey(number: $0)) } + [value])
    }

    private static func assemble(day: DayKey, input: RecoveryInput, sum: RecoverySum, hrvKind: HRVKind?) -> RecoveryDay {
        typealias B = ReadinessConstants.Baseline
        var drivers: [ScoreDriver] = []
        var readings: [String: SignalReading] = [:]
        let heartRate: RecoveryDriver = input.usesRestingHeartRate ? .restingHeartRate : .sleepingHeartRate
        for id in [RecoveryDriver.hrv, heartRate, .sleep, .checkIn, .respiratoryRate, .wristTemperature, .oxygen] {
            var value: Double?, typical: Double?
            if let signal = input.signal(id) {
                value = id == .hrv ? exp(signal.value) : signal.value
                typical = id == .hrv ? exp(signal.baseline.median) : signal.baseline.median
                readings[id.rawValue] = SignalReading(value: signal.value, baseline: signal.baseline,
                                                      z: signal.baseline.z(signal.value), weekZ: signal.baseline.weekZ(signal.week))
            } else if id == .sleep, let sleep = input.sleep {
                value = sleep.score
                typical = sleep.center
            } else if id == .checkIn, let checkIn = input.checkIn {
                value = checkIn.mean
                typical = checkIn.center
            }
            drivers.append(ScoreDriver(id: id.rawValue, metric: id.metric, value: value, typical: typical,
                                       effect: sum.points[id] ?? 0, weight: sum.shares[id] ?? 0, isAvailable: value != nil))
        }
        let nights = [input.hrv, input.heartRate].compactMap { $0?.baseline.count }.min() ?? 0
        let missing = [RecoveryDriver.hrv, heartRate, .sleep].filter { sum.shares[$0] == nil }.map(\.rawValue)
        let state: ScoreState = nights < B.matureNights ? .calibrating(have: nights, need: B.matureNights)
            : missing.isEmpty ? .ready : .partial(missing: missing)
        let score = ScoreResult(kind: .recovery, value: sum.score, low: sum.low, high: sum.high, state: state,
                                drivers: drivers, confidence: sum.confidence, engine: version)
        return RecoveryDay(day: day, score: score, certainty: sum.certainty, hrvKind: hrvKind, hrvReadings: input.hrvReadings,
                           hrvQuality: sum.hrvQuality, isSaturated: sum.isSaturated, readings: readings)
    }
}

/// Last night's Sleep score next to a normal good night of the person.
struct SleepInput {
    var score: Double
    var center: Double
    var spread: Double

    init(score: Double, center: Double, spread: Double) {
        self.score = score
        self.center = center
        self.spread = spread
    }

    /// The center moves from the general one up to the person's own as nights come in, so an ordinary night of a good sleeper
    /// stays neutral. It never moves down.
    init(score: Double, before day: DayKey, history: [DayKey: Double]) {
        typealias C = ReadinessConstants.Recovery
        let baseline = PersonalBaseline.before(day, priorSD: nil) { history[$0] }
        let n = Double(baseline?.count ?? 0), prior = ReadinessConstants.Baseline.priorNights
        self.init(score: score, center: (prior * C.sleepCenter + n * max(baseline?.median ?? 0, C.sleepCenter)) / (prior + n),
                  spread: max(C.sleepSpread, baseline?.sd ?? 0))
    }
}

struct CheckInInput {
    var mean: Double
    var center: Double

    init(mean: Double, earlier: [Double]) {
        typealias C = ReadinessConstants.Recovery
        self.mean = mean
        center = (C.checkInCenter * C.checkInPrior + earlier.reduce(0, +)) / (C.checkInPrior + Double(earlier.count))
    }

    init(mean: Double, before day: DayKey, history: [DayKey: CheckIn]) {
        let days = DayKey.range(day - ReadinessConstants.Baseline.windowDays, day - 1)
        self.init(mean: mean, earlier: days.compactMap { history[$0]?.mean })
    }
}

/// Everything Recovery is made of, already next to its baselines.
struct RecoveryInput {
    struct Signal {
        var value: Double
        var baseline: PersonalBaseline
        /// The last seven days, `value` included.
        var week: [Double]
        var isUsable: Bool { baseline.count >= ReadinessConstants.Baseline.minimumNights }
    }

    var hrv: Signal?
    var hrvReadings = 0
    var hrvSpread = ReadinessConstants.Night.hrvSpreadInNight
    var heartRate: Signal?
    var usesRestingHeartRate = false
    var sleep: SleepInput?
    var checkIn: CheckInInput?
    var respiratoryRate: Signal?
    var wristTemperature: Signal?
    var oxygen: Signal?

    func signal(_ id: RecoveryDriver) -> Signal? {
        switch id {
        case .hrv: hrv
        case .sleepingHeartRate: usesRestingHeartRate ? nil : heartRate
        case .restingHeartRate: usesRestingHeartRate ? heartRate : nil
        case .respiratoryRate: respiratoryRate
        case .wristTemperature: wristTemperature
        case .oxygen: oxygen
        case .sleep, .checkIn: nil
        }
    }
}

/// The arithmetic of Recovery. nil when there is too little to say something about last night.
struct RecoverySum {
    /// How good each part was, in personal units (+ = better than usual).
    var parts: [RecoveryDriver: Double] = [:]
    /// Share of each part, 0…1, together 1.
    var shares: [RecoveryDriver: Double] = [:]
    /// What the guards take away (0 or negative).
    var guards: [RecoveryDriver: Double] = [:]
    var total = 0.0
    var score = 0.0
    var low = 0.0
    var high = 0.0
    /// Points against a normal day. They add up to `score` − 60.
    var points: [RecoveryDriver: Double] = [:]
    var hrvQuality: Double?
    var isSaturated = false
    var certainty = 0.0

    var confidence: Confidence {
        certainty >= ReadinessConstants.Recovery.highConfidence ? .high
            : certainty >= ReadinessConstants.Recovery.mediumConfidence ? .medium : .low
    }

    init?(_ input: RecoveryInput) {
        typealias C = ReadinessConstants.Recovery
        let heartRate: RecoveryDriver = input.usesRestingHeartRate ? .restingHeartRate : .sleepingHeartRate
        // Weights before missing parts are taken out. A missing part is dropped, never filled in with a neutral value.
        var weights: [RecoveryDriver: Double] = [:]
        var errors: [RecoveryDriver: Double] = [:]

        if let signal = input.heartRate, let z = signal.baseline.mixedZ(signal.value, week: signal.week) {
            parts[heartRate] = Stats.clamp(-z, C.worst, C.best)
            weights[heartRate] = C.heartRateWeight
            errors[heartRate] = C.heartRateError
        }
        if let signal = input.hrv, let z = signal.baseline.mixedZ(signal.value, week: signal.week) {
            var part = Stats.clamp(z, C.worst, C.bestHRV)
            if part < 0, (parts[heartRate] ?? 0) >= C.saturationHeartRate {
                part *= C.saturationShare
                isSaturated = true
            }
            let variance = signal.baseline.sd * signal.baseline.sd
            let count = Double(max(1, input.hrvReadings))
            let quality = Stats.clamp(variance / (variance + input.hrvSpread * input.hrvSpread / count), C.minimumQuality, 1)
            parts[.hrv] = part
            weights[.hrv] = C.hrvWeight * quality
            // Only last night's share carries the uncertainty of a few readings.
            errors[.hrv] = ReadinessConstants.Baseline.nightShare * input.hrvSpread / (count.squareRoot() * signal.baseline.sd)
            hrvQuality = quality
        }
        if let sleep = input.sleep, sleep.score.isFinite, sleep.spread > 0 {
            parts[.sleep] = Stats.clamp((sleep.score - sleep.center) / sleep.spread, C.worst, C.best)
            weights[.sleep] = C.sleepWeight
            errors[.sleep] = C.sleepError
        }
        let hasBody = parts[.hrv] != nil || parts[heartRate] != nil
        guard hasBody, parts.count >= 2 else { return nil }
        // Always added up in the same order, so the same input gives the same number to the last digit.
        func sum(_ values: [RecoveryDriver: Double]) -> Double { RecoveryDriver.allCases.reduce(0) { $0 + (values[$1] ?? 0) } }
        let coverage = sum(weights) / (C.hrvWeight + C.heartRateWeight + C.sleepWeight)
        if let checkIn = input.checkIn {
            parts[.checkIn] = Stats.clamp((checkIn.mean - checkIn.center) / C.checkInSpread, C.worst, C.best)
            weights[.checkIn] = C.checkInWeight
            errors[.checkIn] = C.checkInError
        }
        let weight = sum(weights)
        guard weight > 0, weight.isFinite else { return nil }
        shares = weights.mapValues { $0 / weight }

        for (id, signal) in [(RecoveryDriver.respiratoryRate, input.respiratoryRate), (.wristTemperature, input.wristTemperature)] {
            guard let signal, let z = signal.baseline.z(signal.value) else { continue }
            guards[id] = -C.guardSlope * Stats.clamp(z - C.guardStart, 0, C.guardSpan)
        }
        if let signal = input.oxygen, let z = signal.baseline.z(signal.value) {
            guards[.oxygen] = signal.value < C.oxygenLimit ? -C.oxygenSlope * Stats.clamp(-z - C.oxygenStart, 0, C.guardSpan) : 0
        }
        let taken = sum(guards)
        if taken < -C.guardLimit { guards = guards.mapValues { $0 * -C.guardLimit / taken } }

        var effects = guards
        for (id, part) in parts { effects[id] = part * (shares[id] ?? 0) }
        total = sum(effects)
        guard total.isFinite else { return nil }
        score = Self.curve(total)
        let error = RecoveryDriver.allCases.reduce(0) { result, id in
            let part = (shares[id] ?? 0) * (errors[id] ?? 0)
            return result + part * part
        }.squareRoot()
        low = Self.curve(total - error)
        high = Self.curve(total + error)
        // Near zero the curve is a straight line; its slope there replaces 0 / 0.
        let perUnit = abs(total) > 1e-6 ? (score - C.normal) / total : C.slope * C.normal * (100 - C.normal) / 100
        points = effects.mapValues { $0 * perUnit }

        let nights = Double([input.hrv, input.heartRate].compactMap { $0?.baseline.count }.min() ?? 0)
        let maturity = min(1, nights / C.fullConfidenceNights).squareRoot()
        certainty = coverage * maturity * (0.9 + 0.1 * Double(guards.count) / 3)
    }

    /// 0 = a normal day = 60.
    static func curve(_ total: Double) -> Double {
        typealias C = ReadinessConstants.Recovery
        let score = 100 * Stats.logistic(log(C.normal / (100 - C.normal)) + C.slope * total)
        return Stats.clamp(score, C.floor, C.ceiling)
    }
}
