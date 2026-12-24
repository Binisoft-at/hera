import Foundation
import HeraBase
import HeraBuddy
import HeraReadiness
import HeraSleep

/// Everything the widgets, the watch and the complications show. The iPhone writes it, and the watch writes one of its own for the night
/// (`NightContext`). It goes from device to device directly and is never put into iCloud.
public struct HeraSnapshot: Codable, Equatable, Sendable {
    public static let fileName = "snapshot.json"
    public static let currentVersion = 1

    /// One of the four or five reasons on the watch's detail page, already in words.
    public struct Reason: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var detail: String
        public var effect: Double

        public init(id: String, title: String, detail: String, effect: Double) {
            self.id = id
            self.title = title
            self.detail = detail
            self.effect = effect
        }
    }

    public struct Score: Codable, Equatable, Identifiable, Sendable {
        public var result: ScoreResult
        /// "Good", "A bit low" …
        public var word: String
        public var reasons: [Reason]
        public var id: ScoreKind { result.kind }

        public init(result: ScoreResult, word: String, reasons: [Reason] = []) {
            self.result = result
            self.word = word
            self.reasons = reasons
        }
    }

    public struct CurvePoint: Codable, Equatable, Sendable {
        public var date: Date
        public var value: Double
        public var isForecast: Bool

        public init(date: Date, value: Double, isForecast: Bool = false) {
            self.date = date
            self.value = value
            self.isForecast = isForecast
        }
    }

    /// The night, a workout, a meditation: what the curve is cut into.
    public struct Phase: Codable, Equatable, Sendable {
        /// `DayRibbon.Phase.Kind`. One that only a newer iPhone knows is left out.
        public var kind: String
        public var from: Date
        public var to: Date
        public var symbol: String

        public init(kind: String, from: Date, to: Date, symbol: String) {
            self.kind = kind
            self.from = from
            self.to = to
            self.symbol = symbol
        }
    }

    /// The Health Score in whole numbers. It has a day of its own.
    public struct Health: Codable, Equatable, Sendable {
        public var value, body, mind, soul: Int?
        public var word: String?
        /// Against 28 days before. nil when hardly anything moved.
        public var change: Int?
        public var day: DayKey

        public init(value: Int? = nil, body: Int? = nil, mind: Int? = nil, soul: Int? = nil, word: String? = nil, change: Int? = nil, day: DayKey) {
            self.value = value
            self.body = body
            self.mind = mind
            self.soul = soul
            self.word = word
            self.change = change
            self.day = day
        }
    }

    /// A journal question that can be answered on the watch.
    public struct Question: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var symbol: String
        /// nil = yes or no. Otherwise one tap adds this much.
        public var step: Double?
        /// The usual amount, for the first tap on plus.
        public var start: Double?
        public var unit: String
        /// 0 = no, 1 = yes, or the amount. nil = not answered.
        public var answer: Double?

        public init(id: String, title: String, symbol: String, step: Double? = nil, start: Double? = nil, unit: String = "", answer: Double? = nil) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.step = step
            self.start = start
            self.unit = unit
            self.answer = answer
        }

        /// The amount after a tap. From "not answered", plus gives the usual amount and minus says "none", as in the journal on the iPhone.
        public func stepped(up: Bool) -> Double {
            let step = step ?? 1
            guard let answer else { return up ? start ?? step : 0 }
            return max(0, answer + (up ? step : -step))
        }
    }

    public struct PlanItem: Codable, Equatable, Identifiable, Sendable {
        public var program: String
        public var key: String
        public var title: String
        public var symbol: String
        public var time: Date?
        public var minutes: Double?
        public var isDone: Bool
        public var id: String { program + "/" + key }

        public init(program: String, key: String, title: String, symbol: String, time: Date? = nil, minutes: Double? = nil, isDone: Bool = false) {
            self.program = program
            self.key = key
            self.title = title
            self.symbol = symbol
            self.time = time
            self.minutes = minutes
            self.isDone = isDone
        }
    }

    public var version: Int
    public var day: DayKey
    public var updatedAt: Date
    /// The iPhone's language, so the watch speaks the same one.
    public var isGerman: Bool
    public var scores: [Score]
    /// Today's strain zone, 0…100.
    public var strainTarget: ClosedRange<Double>?
    public var headline: String
    public var insight: String
    public var energy: [CurvePoint]
    public var questions: [Question]
    /// The day the questions are about: until 04:00 the evening before. nil in snapshots of older versions.
    public var questionsDay: DayKey?
    public var plan: [PlanItem]
    public var bedtime: Date?
    /// `presence` as text. nil in snapshots of older versions, and a word only a newer iPhone knows must not make everything else unreadable.
    public var presenceRaw: String?

    /// When the person woke up, as far as these numbers know. This and the next four are nil in snapshots of older versions.
    public var nightEnd: Date?
    /// `SleepNight.isJudged`: then an end earlier than the watch's is no missing sleep. nil otherwise.
    public var isNightJudged: Bool?
    /// Until then Sleep and Recovery can still change, because the night may not be over.
    public var settlesAt: Date?
    /// When Apple Health was read for these numbers. `updatedAt` also moves with an answer in the journal.
    public var readAt: Date?
    /// The watch has calculated the night itself.
    public var isFromWatch: Bool?
    /// What `energy` is cut into. This and `health` are nil in snapshots of older versions.
    public var phases: [Phase]?
    public var health: Health?

    public init(day: DayKey, updatedAt: Date, isGerman: Bool = false, scores: [Score] = [], strainTarget: ClosedRange<Double>? = nil,
                headline: String = "", insight: String = "", energy: [CurvePoint] = [], questions: [Question] = [],
                questionsDay: DayKey? = nil, plan: [PlanItem] = [], bedtime: Date? = nil) {
        version = Self.currentVersion
        self.day = day
        self.updatedAt = updatedAt
        self.isGerman = isGerman
        self.scores = scores
        self.strainTarget = strainTarget
        self.headline = headline
        self.insight = insight
        self.energy = energy
        self.questions = questions
        self.questionsDay = questionsDay
        self.plan = plan
        self.bedtime = bedtime
    }

    /// How much of Hera the person wants to see. The watch has no setting of its own.
    public var presence: BuddyPresence {
        get { presenceRaw.flatMap(BuddyPresence.init(rawValue:)) ?? .compact }
        set { presenceRaw = newValue.rawValue }
    }

    public func score(_ kind: ScoreKind) -> Score? { scores.first { $0.id == kind } }

    /// Yesterday's Recovery must never look like today's.
    public func isCurrent(at date: Date = Date()) -> Bool { day == DayKey(date) }

    /// The score to show: from today, or an honest "no data".
    public func result(_ kind: ScoreKind, at date: Date = Date()) -> ScoreResult {
        guard isCurrent(at: date), let score = score(kind) else { return .missing(kind, .nothingRecorded, engine: "none") }
        return score.result
    }

    /// Energy right now, read from the curve, so the watch stays right between two messages.
    public func energyNow(at date: Date = Date()) -> Double? {
        guard isCurrent(at: date), let last = energy.last(where: { $0.date <= date }) else { return nil }
        guard let next = energy.first(where: { $0.date > date }) else { return last.value }
        let share = date.timeIntervalSince(last.date) / next.date.timeIntervalSince(last.date)
        return last.value + (next.value - last.value) * Stats.clamp(share, 0, 1)
    }

    /// True when a face would look the same: whole numbers, words, plan. Widgets reload only when this is false.
    public func looksLike(_ other: HeraSnapshot?) -> Bool {
        guard let other else { return false }
        // Faces show minutes, and the widgets' file keeps no fractions of a second.
        func minute(_ date: Date?) -> Double { date.map { ($0.timeIntervalSince1970 / 60).rounded(.down) } ?? 0 }
        // In small steps with their types: as one long sum it takes the compiler so long that it gives up on a busy machine.
        func face(_ snapshot: HeraSnapshot) -> [String] {
            var parts: [String] = []
            for score in snapshot.scores {
                let result = score.result, number: Int = result.rounded ?? -1
                parts.append("\(result.kind.rawValue) \(number) \(result.state.hasNumber) \(score.word)")
            }
            for item in snapshot.plan {
                let length: Double = (item.minutes ?? 0).rounded()
                parts.append("\(item.id) \(item.title) \(item.isDone) \(minute(item.time)) \(length)")
            }
            for question in snapshot.questions {
                let numbers: [Double] = [question.answer ?? -1, question.step ?? -1, question.start ?? -1]
                parts.append("\(question.id) \(question.title) \(numbers)")
            }
            parts += [snapshot.day.text, snapshot.questionsDay?.text ?? "", snapshot.headline, snapshot.insight]
            parts += ["\(snapshot.isGerman)", "\(minute(snapshot.bedtime))", snapshot.presence.rawValue, "\(minute(snapshot.settlesAt))"]
            if let health = snapshot.health {
                let numbers: [Int] = [health.value, health.body, health.mind, health.soul, health.change].map { $0 ?? -100 }
                parts.append("\(health.day.text) \(health.word ?? "") \(numbers)")
            }
            parts.append(snapshot.strainTarget.map { "\($0.lowerBound.rounded(.down))–\($0.upperBound.rounded(.down))" } ?? "")
            return parts
        }
        return face(self) == face(other)
    }

    /// Only what widgets and complications show. Their folder is shared with the other Binisoft apps, so the journal and all but the first reason stay out
    /// of it. For Recovery that reason can be the check-in: then only its name is in there, no number, because how somebody feels is nobody else's business.
    public var forWidgets: HeraSnapshot {
        var copy = self
        for index in copy.scores.indices {
            copy.scores[index].reasons = copy.scores[index].reasons.prefix(1).map { reason in
                guard reason.id == RecoveryDriver.checkIn.rawValue else { return reason }
                return Reason(id: reason.id, title: reason.title, detail: "", effect: 0)
            }
            (copy.scores[index].result.low, copy.scores[index].result.high) = (nil, nil)
        }
        // The same for the sentence of a tired phase that says how the mornings were rated.
        if copy.insight.contains(FatigueFlag.ratedLow) {
            copy.insight = Self.sentences(copy.insight).filter { !$0.contains(FatigueFlag.ratedLow) }.joined(separator: " ")
        }
        copy.questions = []
        copy.questionsDay = nil
        copy.strainTarget = nil
        copy.bedtime = nil
        copy.phases = nil
        // They show Hera only when there is no snapshot at all.
        copy.presenceRaw = nil
        return copy
    }

    /// With the answers and ticks from the wrist this snapshot doesn't know yet, the oldest first. Each one sets a value, so twice changes nothing.
    public func applying(_ actions: [WatchAction]) -> HeraSnapshot {
        var copy = self
        for action in actions.sorted(by: { $0.date < $1.date }) {
            switch action {
            case .answer(let day, let factor, let value, _):
                guard day == questionsDay ?? self.day, let index = questions.firstIndex(where: { $0.id == factor }) else { continue }
                copy.questions[index].answer = value
            case .mark(let day, let program, let item, let isDone, _):
                guard day == self.day, let index = plan.firstIndex(where: { $0.program == program && $0.key == item }) else { continue }
                copy.plan[index].isDone = isDone
            case .mindful, .refresh: continue
            }
        }
        return copy
    }

    /// Made-up numbers for the widget gallery and screenshots: a day of the demo person on the iPhone, in the words the pages use.
    public static func sample(now: Date = Date()) -> HeraSnapshot {
        let day = DayKey(now)
        func score(_ kind: ScoreKind, _ value: Double, _ word: String, _ reasons: [Reason] = [], state: ScoreState = .ready) -> Score {
            Score(result: ScoreResult(kind: kind, value: value, state: state, confidence: .high, engine: "sample"), word: word, reasons: reasons)
        }
        func usually(_ value: String, _ usual: String) -> String { tr("\(value) · usually \(usual)", "\(value) · sonst \(usual)") }
        let start = day.start()
        func time(_ hour: Double) -> Date { start.addingTimeInterval(hour * 3_600) }
        let curve: [(hour: Double, value: Double)] = [(-1, 34), (1, 48), (3, 61), (5, 71), (7, 79), (9, 68), (11, 56), (13, 50), (13.25, 51), (15, 45), (17, 40), (19, 35), (21, 30),
                                                      (22.75, 26)]
        let program = "sample"
        var sample = HeraSnapshot(
            day: day, updatedAt: now, isGerman: HeraLanguage.isGerman,
            scores: [
                score(.strain, 12, tr("Light", "Leicht"), [
                    Reason(id: "everyday", title: tr("Everyday life", "Alltag"), detail: MetricID.strain.text(12), effect: 12),
                ], state: .provisional),
                score(.recovery, 68, LevelBand(68).title, [
                    Reason(id: "hrv", title: MetricID.hrv.title, detail: usually(MetricID.hrv.text(59), MetricID.hrv.text(58)), effect: 3),
                    Reason(id: "pulse", title: MetricID.sleepingHeartRate.title, detail: usually(MetricID.sleepingHeartRate.text(53), MetricID.sleepingHeartRate.text(53)), effect: 3),
                    Reason(id: "sleep", title: ScoreKind.sleep.title, detail: ScoreKind.sleep.metric.text(90), effect: 2),
                ]),
                score(.sleep, 90, SleepBand.excellent.title, [
                    Reason(id: "duration", title: SleepDriver.duration.title, detail: HeraFormat.duration(minutes: 431), effect: -4),
                ]),
                score(.stress, 26, LevelBand(26).title, state: .provisional),
                score(.energy, 50, LevelBand(50).title, state: .provisional),
                score(.nutrition, 58, tr("Fair", "Mittel"), state: .provisional),
            ],
            strainTarget: 49...69,
            headline: tr("So far today", "Bisher heute"),
            insight: tr("Strain is 12% so far, today's target is 49–69%. Room to move, and less is fine too.",
                        "Deine Belastung ist bisher 12\u{00A0}%, das Ziel heute ist 49–69\u{00A0}%. Da ist noch Platz, weniger ist auch in Ordnung."),
            energy: curve.map { CurvePoint(date: time($0.hour), value: $0.value, isForecast: time($0.hour) > now) },
            questions: [
                Question(id: "alcohol", title: tr("Alcohol", "Alkohol"), symbol: "wineglass", step: 1, unit: tr("drinks", "Getränke")),
                Question(id: "lateMeal", title: tr("Late meal", "Spätes Essen"), symbol: "fork.knife", answer: 0),
            ],
            plan: [
                PlanItem(program: program, key: "coffee", title: tr("Last coffee", "Letzter Kaffee"), symbol: "cup.and.saucer.fill", time: time(13.75)),
                PlanItem(program: program, key: "air", title: tr("Air the bedroom", "Schlafzimmer lüften"), symbol: "wind", time: time(21.25)),
                PlanItem(program: program, key: "light", title: tr("Lights low, screens away", "Licht dimmen, Bildschirme weg"), symbol: "moon.fill", time: time(21.75)),
            ],
            bedtime: time(22.75))
        // The night before, a few quiet minutes after lunch, and the night to come.
        sample.phases = [
            Phase(kind: DayRibbon.Phase.Kind.sleep.rawValue, from: time(-1), to: time(7), symbol: "moon.zzz.fill"),
            Phase(kind: DayRibbon.Phase.Kind.mindful.rawValue, from: time(13), to: time(13.25), symbol: "brain.head.profile"),
            Phase(kind: DayRibbon.Phase.Kind.sleep.rawValue, from: time(22.75), to: time(23.5), symbol: "moon.fill"),
        ]
        sample.health = Health(value: 71, body: 76, mind: 71, soul: 64, word: HealthWord(71).title, change: 2, day: day)
        // The ring and the curve show the same number at every hour.
        if let energy = sample.energyNow(at: now), let index = sample.scores.firstIndex(where: { $0.id == .energy }) {
            sample.scores[index].result.value = energy
            sample.scores[index].word = LevelBand(energy).title
        }
        return sample
    }
}

/// What the watch sends back to the iPhone. Queued by the system until the iPhone is reachable.
public enum WatchAction: Codable, Equatable, Sendable {
    /// `value` nil takes the answer back.
    case answer(day: DayKey, factor: String, value: Double?, at: Date)
    case mark(day: DayKey, program: String, item: String, isDone: Bool, at: Date)
    /// A finished breathing session.
    case mindful(start: Date, end: Date)
    /// "Send me the newest numbers."
    case refresh

    /// When it was tapped.
    public var date: Date {
        switch self {
        case .answer(_, _, _, let at), .mark(_, _, _, _, let at): at
        case .mindful(_, let end): end
        case .refresh: .distantPast
        }
    }

    static let key = "action"

    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.key: data]
    }

    public init?(message: [String: Any]) {
        guard let data = message[Self.key] as? Data, let action = try? JSONDecoder().decode(WatchAction.self, from: data) else { return nil }
        self = action
    }
}

extension HeraSnapshot {
    static let key = "snapshot"

    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.key: data]
    }

    public init?(message: [String: Any]) {
        guard let data = message[Self.key] as? Data, let snapshot = try? JSONDecoder().decode(HeraSnapshot.self, from: data) else { return nil }
        self = snapshot
    }

    private static let erasedKey = "erased"

    /// "The health data were deleted on the iPhone at this moment."
    public static func eraseMessage(at date: Date) -> [String: Any] { [erasedKey: date] }

    /// nil in every other message.
    public static func erasedAt(in message: [String: Any]) -> Date? { message[erasedKey] as? Date }
}
