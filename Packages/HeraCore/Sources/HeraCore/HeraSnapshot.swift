import Foundation
import HeraBase

/// Everything the widgets, the watch and the complications show. The iPhone writes it; nobody else calculates anything.
/// It goes from device to device directly and is never put into iCloud.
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

    public struct Vital: Codable, Equatable, Identifiable, Sendable {
        public var metric: MetricID
        public var value: Double
        public var word: String
        public var isUsual: Bool
        public var id: MetricID { metric }

        public init(metric: MetricID, value: Double, word: String, isUsual: Bool) {
            self.metric = metric
            self.value = value
            self.word = word
            self.isUsual = isUsual
        }
    }

    /// A journal question that can be answered on the watch.
    public struct Question: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var symbol: String
        /// nil = yes or no. Otherwise one tap adds this much.
        public var step: Double?
        public var unit: String
        /// 0 = no, 1 = yes, or the amount. nil = not answered.
        public var answer: Double?

        public init(id: String, title: String, symbol: String, step: Double? = nil, unit: String = "", answer: Double? = nil) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.step = step
            self.unit = unit
            self.answer = answer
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
    public var vitals: [Vital]
    public var questions: [Question]
    /// The day the questions are about: until 04:00 the evening before. nil in snapshots of older versions.
    public var questionsDay: DayKey?
    public var plan: [PlanItem]
    public var wokeAt: Date?
    public var windDownAt: Date?
    public var bedtime: Date?
    public var lastWorkoutEnd: Date?

    public init(day: DayKey, updatedAt: Date, isGerman: Bool = false, scores: [Score] = [], strainTarget: ClosedRange<Double>? = nil,
                headline: String = "", insight: String = "", energy: [CurvePoint] = [], vitals: [Vital] = [], questions: [Question] = [],
                questionsDay: DayKey? = nil, plan: [PlanItem] = [], wokeAt: Date? = nil, windDownAt: Date? = nil, bedtime: Date? = nil, lastWorkoutEnd: Date? = nil) {
        version = Self.currentVersion
        self.day = day
        self.updatedAt = updatedAt
        self.isGerman = isGerman
        self.scores = scores
        self.strainTarget = strainTarget
        self.headline = headline
        self.insight = insight
        self.energy = energy
        self.vitals = vitals
        self.questions = questions
        self.questionsDay = questionsDay
        self.plan = plan
        self.wokeAt = wokeAt
        self.windDownAt = windDownAt
        self.bedtime = bedtime
        self.lastWorkoutEnd = lastWorkoutEnd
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
        func face(_ snapshot: HeraSnapshot) -> [String] {
            snapshot.scores.map { "\($0.result.kind.rawValue) \($0.result.rounded ?? -1) \($0.result.state.hasNumber) \($0.word)" }
                + snapshot.plan.map { "\($0.id) \($0.title) \($0.isDone)" }
                + snapshot.questions.map { "\($0.id) \($0.answer ?? -1)" }
                + snapshot.vitals.map { "\($0.metric.rawValue) \($0.metric.text($0.value)) \($0.isUsual)" }
                + [snapshot.day.text, snapshot.questionsDay?.text ?? "", snapshot.headline, snapshot.insight, "\(snapshot.isGerman)", "\(snapshot.bedtime?.timeIntervalSince1970 ?? 0)"]
        }
        return face(self) == face(other)
    }

    /// Made-up numbers for the widget gallery and screenshots.
    public static func sample(now: Date = Date()) -> HeraSnapshot {
        let day = DayKey(now)
        func score(_ kind: ScoreKind, _ value: Double, _ word: String, _ reasons: [Reason] = [], state: ScoreState = .ready) -> Score {
            Score(result: ScoreResult(kind: kind, value: value, state: state, confidence: .high, engine: "sample"), word: word, reasons: reasons)
        }
        let start = day.start()
        let curve: [(Double, Double)] = [(7, 82), (9, 76), (11, 68), (13, 61), (15, 55), (17, 47), (19, 38), (21, 30), (22.5, 24)]
        let hour = now.timeIntervalSince(start) / 3_600
        return HeraSnapshot(
            day: day, updatedAt: now, isGerman: HeraLanguage.isGerman,
            scores: [
                score(.strain, 46, tr("Building up", "Im Aufbau"), [
                    Reason(id: "run", title: tr("Morning run", "Morgenlauf"), detail: tr("34 min, zone 2", "34 min, Zone 2"), effect: 31),
                    Reason(id: "everyday", title: tr("Everyday movement", "Alltag"), detail: tr("6,240 steps", "6.240 Schritte"), effect: 15),
                ], state: .provisional),
                score(.recovery, 74, tr("Good", "Gut"), [
                    Reason(id: "hrv", title: tr("Heart rate variability", "Herzfrequenzvariabilität"), detail: tr("58 ms, usually 52", "58 ms, sonst 52"), effect: 8),
                    Reason(id: "sleep", title: tr("Sleep", "Schlaf"), detail: "86 %", effect: 5),
                    Reason(id: "resting", title: tr("Resting heart rate", "Ruhepuls"), detail: tr("54, usually 53", "54, sonst 53"), effect: -1),
                ]),
                score(.sleep, 86, tr("Very good", "Sehr gut"), [
                    Reason(id: "duration", title: tr("Duration", "Dauer"), detail: tr("7 h 48 min", "7 h 48 min"), effect: 4),
                ]),
                score(.stress, 32, tr("Calm", "Ruhig"), state: .provisional),
                score(.energy, 61, tr("Good", "Gut"), state: .provisional),
                score(.nutrition, 58, tr("Fair", "Mittel"), state: .provisional),
            ],
            strainTarget: 52...68,
            headline: tr("A good day to train", "Ein guter Tag für Training"),
            insight: tr("Your heart rate variability is above your usual range. You can go for your full session today.",
                        "Deine Herzfrequenzvariabilität liegt über deinem üblichen Bereich. Heute passt die volle Einheit."),
            energy: curve.map { CurvePoint(date: start.addingTimeInterval($0.0 * 3_600), value: $0.1, isForecast: $0.0 > hour) },
            vitals: [
                Vital(metric: .restingHeartRate, value: 54, word: tr("Usual", "Üblich"), isUsual: true),
                Vital(metric: .respiratoryRate, value: 14.2, word: tr("Usual", "Üblich"), isUsual: true),
            ],
            questions: [
                Question(id: "alcohol", title: tr("Alcohol", "Alkohol"), symbol: "wineglass", step: 1, unit: tr("drinks", "Gläser")),
                Question(id: "lateMeal", title: tr("Late meal", "Spätes Essen"), symbol: "fork.knife", answer: 0),
            ],
            plan: [
                PlanItem(program: "sample", key: "breathing", title: tr("Evening breathing", "Abendatmung"), symbol: "wind",
                         time: start.addingTimeInterval(21.5 * 3_600), minutes: 5),
            ],
            wokeAt: start.addingTimeInterval(6.9 * 3_600), windDownAt: start.addingTimeInterval(21.75 * 3_600), bedtime: start.addingTimeInterval(22.5 * 3_600))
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
}
