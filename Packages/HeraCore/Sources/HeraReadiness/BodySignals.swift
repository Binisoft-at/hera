import Foundation
import HeraBase

/// Something that explains a restless body without being ill.
public enum BodyContext: String, Codable, CaseIterable, Sendable {
    case alcohol
    /// Strain of 80 or more.
    case hardTraining
    /// Two time zones or more.
    case travel
    case vaccination, altitude

    public var title: String {
        switch self {
        case .alcohol: tr("alcohol", "Alkohol")
        case .hardTraining: tr("hard training", "hartes Training")
        case .travel: tr("travelling across time zones", "Reisen über Zeitzonen")
        case .vaccination: tr("a vaccination", "eine Impfung")
        case .altitude: tr("being at altitude", "Aufenthalt in der Höhe")
        }
    }
}

/// How far last night was from usual, over several signals at once.
public struct BodyNight: Codable, Equatable, Sendable {
    public struct Part: Codable, Equatable, Sendable {
        public var signal: RecoveryDriver
        /// In the metric's unit; ms for HRV.
        public var value: Double
        public var typical: Double
        /// 0…3 (HRV 0…1.5); 0 = nothing unusual.
        public var points: Double

        public init(signal: RecoveryDriver, value: Double, typical: Double, points: Double) {
            self.signal = signal
            self.value = value
            self.typical = typical
            self.points = points
        }
    }

    public var day: DayKey
    public var parts: [Part]

    public init(day: DayKey, parts: [Part]) {
        self.day = day
        self.parts = parts
    }

    public var index: Double { parts.reduce(0) { $0 + $1.points } }
    /// Signals that moved.
    public var moved: [RecoveryDriver] { parts.filter { $0.points > 0 }.map(\.signal) }
    /// Moved signals without HRV, which moves for many reasons.
    var hardCount: Int { moved.filter { $0 != .hrv }.count }
}

public enum BodyAlertLevel: String, Codable, CaseIterable, Sendable {
    /// A quiet line in the Health Monitor.
    case notice
    /// A card.
    case alert
    /// A card after a single, very clear night.
    case strong
}

/// What the monitor remembers from night to night. Device only.
public struct BodyEpisode: Codable, Equatable, Sendable {
    public var lastNight: BodyNight?
    public var lastContext: [BodyContext] = []
    /// Nights in a row with a high index.
    public var highNights = 0
    public var isActive = false
    public var startedOn: DayKey?
    public var endedOn: DayKey?
    /// Calm nights in a row.
    public var calmNights = 0
    /// The last night that wasn't calm.
    public var lastRestless: DayKey?
    public var hasPushed = false
    public var lastPush: DayKey?

    public init() {}

    /// For two weeks after an episode heart rate and HRV can swing, so unusually good values shouldn't be celebrated.
    public func isSettling(on day: DayKey) -> Bool {
        if isActive { return true }
        guard let endedOn else { return false }
        return (0...ReadinessConstants.BodyAlert.settlingDays).contains(day - endedOn)
    }

    /// Two calm nights in a row end an episode. Without two nights in a row it ends when the last restless one is long ago.
    mutating func endIfOver(on day: DayKey) {
        typealias C = ReadinessConstants.BodyAlert
        guard isActive, let last = lastRestless ?? lastNight?.day, calmNights >= C.calmNights || day - last >= C.forgottenDays else { return }
        isActive = false
        endedOn = day
    }
}

/// Result of one night.
public struct BodyUpdate: Codable, Equatable, Sendable {
    public var day: DayKey
    /// nil when fewer than two of heart rate, breathing rate and temperature can be compared.
    public var night: BodyNight?
    public var level: BodyAlertLevel?
    /// Likely explanations from the journal; they silence the notification for two nights.
    public var context: [BodyContext]
    /// Send one notification. True at most once per episode and once a week.
    public var isPush: Bool
    /// The memory to pass on to the next night.
    public var episode: BodyEpisode

    public init(day: DayKey, night: BodyNight? = nil, level: BodyAlertLevel? = nil, context: [BodyContext] = [],
                isPush: Bool = false, episode: BodyEpisode) {
        self.day = day
        self.night = night
        self.level = level
        self.context = context
        self.isPush = isPush
        self.episode = episode
    }
}

/// The person's answer to a card. Kept for review; it never changes the rules on its own.
public enum BodyFeedback: String, Codable, CaseIterable, Sendable, Identifiable {
    case sick, fine, other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sick: tr("I feel ill", "Ich fühle mich krank")
        case .fine: tr("I'm fine", "Mir geht es gut")
        case .other: tr("Something else", "Etwas anderes")
        }
    }
}

/// Notices when several body signals leave the usual range together. One signal alone is too noisy: in a large study a
/// rule on resting heart rate alone still flagged about one healthy day in eight (Alavi 2022).
public enum BodySignalMonitor {
    /// Last night next to usual. nil when fewer than two of the three hard signals can be compared.
    public static func night(_ day: DayKey, nights: [DayKey: NightSignals]) -> BodyNight? {
        typealias C = ReadinessConstants.BodyAlert
        typealias SD = ReadinessConstants.PriorSD
        guard let night = nights[day] else { return nil }
        func part(_ signal: RecoveryDriver, _ value: Double?, _ priorSD: Double, minimum: Double, share: Double = 1,
                  sign: Double = 1, _ past: (NightSignals) -> Double?) -> BodyNight.Part? {
            guard let value, let baseline = PersonalBaseline.before(day, priorSD: priorSD, value: { nights[$0].flatMap(past) }),
                  baseline.count >= C.minimumNights, let z = baseline.z(value) else { return nil }
            // The tolerance keeps a change of exactly the minimum from failing on rounding.
            let isEnough = sign * (value - baseline.median) >= minimum - 1e-9
            let points = isEnough ? share * Stats.clamp(sign * z - C.start, 0, C.span) : 0
            let isLog = signal == .hrv
            return BodyNight.Part(signal: signal, value: isLog ? exp(value) : value,
                                  typical: isLog ? exp(baseline.median) : baseline.median, points: points)
        }
        let hard = [
            part(.sleepingHeartRate, night.sleepingHeartRate, SD.sleepingHeartRate, minimum: C.heartRateRise) { $0.sleepingHeartRate },
            part(.respiratoryRate, night.respiratoryRate, SD.respiratoryRate, minimum: C.respiratoryRise) { $0.respiratoryRate },
            part(.wristTemperature, night.wristTemperature, SD.wristTemperature, minimum: C.temperatureRise) { $0.wristTemperature },
        ].compactMap { $0 }
        guard hard.count >= C.minimumSignals else { return nil }
        let hrv = RecoveryEngine.hrvKind(for: day, nights: nights).flatMap { kind in
            part(.hrv, night.hrv(kind)?.lnMedian, SD.hrv(kind), minimum: C.hrvDrop, share: C.hrvShare, sign: -1) { $0.hrv(kind)?.lnMedian }
        }
        return BodyNight(day: day, parts: hard + [hrv].compactMap { $0 })
    }

    /// Moves the monitor on by one night. Go through the days in order; a day that is computed again starts from the
    /// episode of the day before.
    /// - Parameter context: explanations from the journal for this night (the day before it).
    public static func update(_ episode: BodyEpisode, on day: DayKey, night: BodyNight?, context: Set<BodyContext>) -> BodyUpdate {
        typealias C = ReadinessConstants.BodyAlert
        var next = episode
        let tonight = BodyContext.allCases.filter(context.contains)
        guard let night else {
            next.endIfOver(on: day)
            return BodyUpdate(day: day, context: tonight, episode: next)
        }
        let index = night.index
        let previous = episode.lastNight.flatMap { $0.day == day - 1 ? $0 : nil }
        // An explanation reaches into the following night too.
        let explained = BodyContext.allCases.filter { context.contains($0) || (previous != nil && episode.lastContext.contains($0)) }
        next.highNights = index >= C.alert ? (previous == nil ? 1 : episode.highNights + 1) : 0
        next.calmNights = index < C.calm ? (previous == nil ? 1 : episode.calmNights + 1) : 0
        if index >= C.calm { next.lastRestless = day }
        next.lastNight = night
        next.lastContext = tonight

        let isHigh = { (night: BodyNight) in night.index >= C.alert && night.moved.count >= C.minimumSignals }
        var level: BodyAlertLevel?
        if index >= C.strong, night.hardCount >= C.minimumSignals {
            level = .strong
        } else if isHigh(night), night.hardCount >= 1, let previous, isHigh(previous) {
            level = .alert
        } else if index >= C.notice, night.moved.count >= C.minimumSignals {
            level = .notice
        }

        var isPush = false
        if level == .alert || level == .strong {
            if !next.isActive {
                next.isActive = true
                next.startedOn = day
                next.endedOn = nil
                next.hasPushed = false
            }
            let isExplained = !explained.isEmpty && next.highNights < C.contextNights
            let isRested = next.lastPush.map { day - $0 >= C.daysBetweenPushes } ?? true
            isPush = !isExplained && !next.hasPushed && isRested
            if isPush {
                next.hasPushed = true
                next.lastPush = day
            }
        }
        next.endIfOver(on: day)
        return BodyUpdate(day: day, night: night, level: level, context: level == nil ? tonight : explained, isPush: isPush, episode: next)
    }

    /// The whole history in one go, oldest day first. Only act on `isPush` of the last day.
    public static func run(_ days: [DayKey], nights: [DayKey: NightSignals], context: [DayKey: Set<BodyContext>] = [:],
                           from start: BodyEpisode = BodyEpisode()) -> [BodyUpdate] {
        var episode = start
        return days.sorted().map { day in
            let update = update(episode, on: day, night: night(day, nights: nights), context: context[day] ?? [])
            episode = update.episode
            return update
        }
    }

    /// Explanations for the night that ends on `day`, taken from the day before it.
    /// - Parameter timeZoneChangeHours: difference between the time zones of the last two days.
    public static func context(strainYesterday: Double?, alcoholYesterday: Bool = false, timeZoneChangeHours: Double = 0,
                               vaccination: Bool = false, altitude: Bool = false) -> Set<BodyContext> {
        var result: Set<BodyContext> = []
        if alcoholYesterday { result.insert(.alcohol) }
        if let strainYesterday, strainYesterday >= ReadinessConstants.BodyAlert.hardStrain { result.insert(.hardTraining) }
        if abs(timeZoneChangeHours) >= 2 { result.insert(.travel) }
        if vaccination { result.insert(.vaccination) }
        if altitude { result.insert(.altitude) }
        return result
    }
}

/// Signs of fatigue: a week of low HRV and a raised heart rate together with much training or bad mornings.
public struct FatigueFlag: Codable, Equatable, Sendable {
    public var day: DayKey
    /// Highest cardio load ratio of the three days (1.3 = 30 % more than usual); nil when the load engine has none.
    public var loadRatio: Double?
    /// Mean of the last check-ins; nil without answers.
    public var checkIn: Double?

    public init(day: DayKey, loadRatio: Double? = nil, checkIn: Double? = nil) {
        self.day = day
        self.loadRatio = loadRatio
        self.checkIn = checkIn
    }
}

public enum FatigueMonitor {
    /// A card for `day`, or nil. Never a notification. No single marker is accepted for overtraining (Meeusen 2013), so
    /// three signs have to agree for three days.
    /// - Parameters:
    ///   - loadRatio: the load engine's cardio load ratio per day, only where it judges the ratio itself.
    ///   - episode: an open body-signal episode explains the same signs, so there is no second card.
    ///   - lastShown: day of the last card; at most one in two weeks.
    public static func flag(on day: DayKey, nights: [DayKey: NightSignals], loadRatio: [DayKey: Double],
                            checkIns: [DayKey: CheckIn] = [:], episode: BodyEpisode? = nil, lastShown: DayKey? = nil) -> FatigueFlag? {
        typealias C = ReadinessConstants.Fatigue
        guard episode?.isActive != true, lastShown.map({ day - $0 >= C.daysBetweenCards }) ?? true,
              let kind = RecoveryEngine.hrvKind(for: day, nights: nights) else { return nil }
        let days = day.lastDays(C.days)
        guard days.allSatisfy({ isShifted($0, nights: nights, kind: kind) }) else { return nil }

        let ratio = days.compactMap { loadRatio[$0] }.filter(\.isFinite).max()
        // One bad morning isn't a pattern, so the mean needs two answers.
        let answers = days.compactMap { checkIns[$0]?.mean }
        let feeling = answers.count >= C.minimumCheckIns ? Stats.mean(answers) : nil
        let isLoaded = (ratio ?? 0) > C.loadRatio, isTired = (feeling ?? .infinity) <= C.checkIn
        return isLoaded || isTired ? FatigueFlag(day: day, loadRatio: ratio, checkIn: feeling) : nil
    }

    /// The week up to `day`: HRV clearly under and heart rate clearly over the usual value.
    private static func isShifted(_ day: DayKey, nights: [DayKey: NightSignals], kind: HRVKind) -> Bool {
        typealias SD = ReadinessConstants.PriorSD
        func shift(_ priorSD: Double, _ value: (NightSignals) -> Double?) -> Double? {
            let past = { (day: DayKey) in nights[day].flatMap(value) }
            guard let baseline = PersonalBaseline.before(day, priorSD: priorSD, value: past),
                  baseline.count >= ReadinessConstants.Fatigue.minimumNights,
                  let week = baseline.weekZ(day.lastDays(ReadinessConstants.Baseline.weekDays).compactMap(past)) else { return nil }
            return week * ReadinessConstants.Baseline.weekUnit
        }
        guard let hrv = shift(SD.hrv(kind), { $0.hrv(kind)?.lnMedian }),
              let rate = shift(SD.sleepingHeartRate, { $0.sleepingHeartRate }) else { return false }
        return hrv < -ReadinessConstants.Fatigue.shift && rate > ReadinessConstants.Fatigue.shift
    }
}
