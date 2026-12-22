import Foundation
import HeraBase

/// A word list that reads English, German and the usual variants.
protocol PlanVocabulary: RawRepresentable, CaseIterable where RawValue == String {
    var aliases: [String] { get }
}

extension PlanVocabulary {
    static func read(_ text: String) -> Self? {
        let word = PlanWords.squeeze(text)
        guard !word.isEmpty else { return nil }
        return allCases.first { PlanWords.squeeze($0.rawValue) == word } ?? allCases.first { $0.aliases.contains(word) }
    }

    static var allowed: String { allCases.map(\.rawValue).joined(separator: ", ") }
}

/// What a planned line of a day is.
public enum ItemKind: String, Codable, CaseIterable, Sendable, PlanVocabulary {
    case session, habit, supplement, reminder, card
    /// A test or milestone: something to measure or reach.
    case test

    var aliases: [String] {
        switch self {
        case .session: ["day", "workout", "practice", "unit", "einheit", "sitzung", "trainingseinheit", "trainingstag", "uebung", "tag"]
        case .habit: ["dailyhabit", "gewohnheit", "routine"]
        case .supplement: ["protocol", "protocolitem", "intake", "nahrungsergaenzung", "praeparat", "protokoll", "einnahme"]
        case .reminder: ["notification", "erinnerung"]
        case .card: ["reading", "readingcard", "article", "note", "info", "karte", "lesekarte", "artikel", "hinweis"]
        case .test: ["milestone", "benchmark", "meilenstein", "etappe", "check"]
        }
    }

    public var title: String {
        switch self {
        case .session: tr("Session", "Einheit")
        case .habit: tr("Habit", "Gewohnheit")
        case .supplement: tr("Supplement", "Nahrungsergänzung")
        case .reminder: tr("Reminder", "Erinnerung")
        case .card: tr("Reading", "Lesekarte")
        case .test: tr("Test", "Test")
        }
    }

    public var symbol: String {
        switch self {
        case .session: "figure.run"
        case .habit: "checkmark.circle"
        case .supplement: "pills"
        case .reminder: "bell"
        case .card: "book"
        case .test: "flag.checkered"
        }
    }

    /// Counts for "7 of 8 done". Reading cards and reminders are offers, nobody has to do them.
    public var counts: Bool { self != .reminder && self != .card }
}

/// What kind of session it is: a workout Apple Health knows, or something calmer.
public enum SessionKind: TextCoded {
    case activity(ActivityKind)
    case breathing, meditation, audio, routine, sauna, cold, reading, measurement

    private static let calm: [(SessionKind, String, [String])] = [
        (.breathing, "breathing", ["breath", "breathwork", "breathe", "atmung", "atmen", "atemuebung"]),
        (.meditation, "meditation", ["mindfulness", "bodyscan", "meditieren", "achtsamkeit"]),
        (.audio, "audio", ["audioguide", "guided", "listen", "hoeren", "gefuehrt", "sprachanleitung"]),
        (.routine, "routine", ["winddown", "ritual", "evening", "morning", "sleep", "abendroutine", "morgenroutine", "schlaf"]),
        (.sauna, "sauna", ["heat", "hitze"]),
        (.cold, "cold", ["coldplunge", "icebath", "coldshower", "kalt", "eisbad", "kaltdusche"]),
        (.reading, "reading", ["read", "study", "lesen"]),
        (.measurement, "measurement", ["measure", "test", "messung", "messen"]),
    ]

    private static let activityWords: [String: ActivityKind] = [
        "gym": .strength, "lifting": .strength, "weights": .strength, "kraft": .strength, "krafttraining": .strength, "resistance": .strength,
        "bodyweight": .functionalStrength, "abs": .core, "rumpf": .core, "interval": .hiit, "intervals": .hiit, "intervalle": .hiit,
        "cardio": .mixedCardio, "endurance": .mixedCardio, "ausdauer": .mixedCardio, "stretch": .stretching, "dehnen": .stretching,
        "walk": .walking, "spaziergang": .walking, "gehen": .walking, "hike": .hiking, "wandern": .hiking, "run": .running, "jog": .running,
        "jogging": .running, "laufen": .running, "bike": .cycling, "biking": .cycling, "ride": .cycling, "spinning": .cycling, "rad": .cycling,
        "radfahren": .cycling, "ergometer": .cycling, "swim": .swimming, "schwimmen": .swimming, "row": .rowing, "rower": .rowing, "rudern": .rowing,
        "stairclimber": .stairs, "crosstrainer": .elliptical, "langlaufen": .crossCountrySkiing, "skiing": .downhillSkiing, "ski": .downhillSkiing,
        "soccer": .football, "fussball": .football, "badminton": .racket, "squash": .racket, "padel": .racket, "boxing": .martialArts,
        "workout": .other, "training": .other, "sport": .other, "sports": .other,
    ]

    public init?(code: String) {
        let word = PlanWords.squeeze(code)
        guard !word.isEmpty else { return nil }
        if let match = Self.calm.first(where: { $0.1 == word || $0.2.contains(word) }) { self = match.0; return }
        if let kind = ActivityKind.allCases.first(where: { PlanWords.squeeze($0.rawValue) == word }) ?? Self.activityWords[word] {
            self = .activity(kind)
            return
        }
        return nil
    }

    public var code: String {
        if case .activity(let kind) = self { return kind.rawValue }
        return Self.calm.first { $0.0 == self }?.1 ?? "routine"
    }

    static var allowed: String { (calm.map(\.1) + ActivityKind.allCases.map(\.rawValue)).joined(separator: ", ") }

    /// Counts as a workout: it is dropped on sick days and starts "after workout" times.
    public var isWorkout: Bool {
        guard case .activity(let kind) = self else { return false }
        return ![.stretching, .mobility, .mindAndBody].contains(kind)
    }

    public var title: String {
        switch self {
        case .activity(let kind): kind.title
        case .breathing: tr("Breathing", "Atmung")
        case .meditation: tr("Meditation", "Meditation")
        case .audio: tr("Audio guide", "Audio-Anleitung")
        case .routine: tr("Routine", "Routine")
        case .sauna: tr("Sauna", "Sauna")
        case .cold: tr("Cold", "Kälte")
        case .reading: tr("Reading", "Lesen")
        case .measurement: tr("Measurement", "Messung")
        }
    }

    public var symbol: String {
        switch self {
        case .activity(let kind): kind.symbol
        case .breathing: "wind"
        case .meditation: "figure.mind.and.body"
        case .audio: "headphones"
        case .routine: "moon.stars"
        case .sauna: "flame"
        case .cold: "snowflake"
        case .reading: "book"
        case .measurement: "ruler"
        }
    }
}

public enum StepKind: String, Codable, CaseIterable, Sendable, PlanVocabulary {
    /// An instruction; the person taps "Next".
    case instruction
    /// Runs for `seconds`, then goes on by itself.
    case timer
    /// A number of repetitions.
    case count
    case breathe
    /// A value to enter, for a metric.
    case measure
    case question
    case check
    /// A pause. The one at the end of the last round is left out.
    case rest
    /// Only spoken; goes on when the voice has finished.
    case audio

    var aliases: [String] {
        switch self {
        case .instruction: ["do", "text", "task", "activity", "anleitung", "aufgabe", "anweisung"]
        case .timer: ["time", "timed", "hold", "work", "interval", "zeit", "halten", "belastung"]
        case .count: ["reps", "repetitions", "wiederholungen", "anzahl", "zaehlen"]
        case .breathe: ["breath", "breathing", "atmen", "atmung"]
        case .measure: ["measurement", "messen", "messung"]
        case .question: ["ask", "frage"]
        case .check: ["checklist", "checkbox", "abhaken", "checkliste"]
        case .rest: ["pause", "break", "recovery", "erholung"]
        case .audio: ["speak", "say", "voice", "listen", "sprechen", "stimme", "hoeren"]
        }
    }

    /// Shown when the author gave no title.
    public var title: String {
        switch self {
        case .instruction: tr("Next step", "Nächster Schritt")
        case .timer: tr("Timer", "Timer")
        case .count: tr("Repetitions", "Wiederholungen")
        case .breathe: tr("Breathe", "Atmen")
        case .measure: tr("Measure", "Messen")
        case .question: tr("Question", "Frage")
        case .check: tr("Tick off", "Abhaken")
        case .rest: tr("Rest", "Pause")
        case .audio: tr("Listen", "Zuhören")
        }
    }
}

/// How hard, in words or as a heart rate zone 1…5.
public enum Intensity: TextCoded {
    case rest, easy, moderate, hard
    case zone(Int)

    public init?(code: String) {
        let word = PlanWords.squeeze(code)
        switch word {
        case "rest", "recovery", "pause", "erholung", "ruhe": self = .rest
        case "easy", "light", "low", "leicht", "locker": self = .easy
        case "moderate", "medium", "tempo", "mittel", "zuegig": self = .moderate
        case "hard", "high", "vigorous", "max", "hart", "intensiv", "anstrengend": self = .hard
        default:
            let digits = word.drop { !$0.isNumber }
            guard word.hasPrefix("z"), let zone = Int(digits), (1...5).contains(zone), ["z", "zone"].contains(String(word.prefix(word.count - digits.count)))
            else { return nil }
            self = .zone(zone)
        }
    }

    public var code: String {
        switch self {
        case .rest: "rest"
        case .easy: "easy"
        case .moderate: "moderate"
        case .hard: "hard"
        case .zone(let zone): "zone\(zone)"
        }
    }

    /// Zones 4 and 5 are hard, 3 is moderate (the same split as the metrics "Zones 2 and 3" and "Zones 4 and 5", with 3 in between).
    public var isHard: Bool {
        if case .zone(let zone) = self { return zone >= 4 }
        return self == .hard
    }

    public var zone: Int? {
        if case .zone(let zone) = self { return zone }
        return nil
    }

    public var title: String {
        switch self {
        case .rest: tr("Recovery", "Erholung")
        case .easy: tr("Easy", "Locker")
        case .moderate: tr("Moderate", "Mittel")
        case .hard: tr("Hard", "Hart")
        case .zone(let zone): "Zone \(zone)"
        }
    }
}

/// How the voice speaks. The same six styles as in Maria.
public enum VoiceStyle: String, Codable, CaseIterable, Sendable, PlanVocabulary {
    case meditative, calm, neutral, motivational, prayerful, sleepy

    var aliases: [String] {
        switch self {
        case .meditative: ["soft", "gentle", "slow", "meditativ", "sanft", "langsam"]
        case .calm: ["soothing", "relaxed", "warm", "ruhig", "entspannt"]
        case .neutral: ["normal", "plain", "default", "sachlich", "standard"]
        case .motivational: ["motivating", "energetic", "coach", "motivierend", "energisch"]
        case .prayerful: ["prayer", "reverent", "andaechtig", "gebet"]
        case .sleepy: ["sleep", "drowsy", "schlaefrig", "muede"]
        }
    }

    public var title: String {
        switch self {
        case .meditative: tr("Meditative", "Meditativ")
        case .calm: tr("Calm", "Ruhig")
        case .neutral: tr("Neutral", "Neutral")
        case .motivational: tr("Motivating", "Motivierend")
        case .prayerful: tr("Prayerful", "Andächtig")
        case .sleepy: tr("Sleepy", "Schläfrig")
        }
    }
}

/// Background sound while a session runs. Names as in Maria, so her generator can play them.
public enum BackgroundSound: String, Codable, CaseIterable, Sendable, PlanVocabulary {
    case silence = "none"
    case rain, ocean, wind, night, drone, bowls
    case brownNoise = "brown_noise"
    case pinkNoise = "pink_noise"

    var aliases: [String] {
        switch self {
        case .silence: ["silence", "off", "stille", "aus", "keine", "keiner"]
        case .rain: ["regen"]
        case .ocean: ["sea", "waves", "meer", "wellen"]
        case .wind: []
        case .night: ["crickets", "nacht", "grillen"]
        case .drone: ["pad", "ambient"]
        case .bowls: ["singingbowls", "klangschalen", "schalen"]
        case .brownNoise: ["brown", "braunesrauschen"]
        case .pinkNoise: ["pink", "whitenoise", "white", "rosarauschen", "rosa"]
        }
    }

    public var title: String {
        switch self {
        case .silence: tr("Silence", "Stille")
        case .rain: tr("Rain", "Regen")
        case .ocean: tr("Ocean", "Meer")
        case .wind: tr("Wind", "Wind")
        case .night: tr("Night", "Nacht")
        case .drone: tr("Soft tone", "Klangteppich")
        case .bowls: tr("Singing bowls", "Klangschalen")
        case .brownNoise: tr("Brown noise", "Braunes Rauschen")
        case .pinkNoise: tr("Pink noise", "Rosa Rauschen")
        }
    }
}

/// Which voice speaks.
public enum VoiceChoice: TextCoded {
    case female, male
    /// The voice of the device, free and offline.
    case system
    /// A voice id of ElevenLabs.
    case id(String)

    public init?(code: String) {
        let text = code.trimmingCharacters(in: .whitespaces)
        switch PlanWords.squeeze(text) {
        case "female", "woman", "weiblich", "frau": self = .female
        case "male", "man", "maennlich", "mann": self = .male
        case "system", "apple", "device", "offline", "geraet": self = .system
        default:
            // Voice ids are 20 letters and digits; leave some room.
            guard (8...64).contains(text.count), text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
            self = .id(text)
        }
    }

    public var code: String {
        switch self {
        case .female: "female"
        case .male: "male"
        case .system: "system"
        case .id(let id): id
        }
    }
}

/// Bells of a session or a step.
public struct BellRule: TextCoded {
    public var atStart: Bool
    public var atEnd: Bool
    /// Seconds between interval bells.
    public var every: Double?

    public init(atStart: Bool = false, atEnd: Bool = false, every: Double? = nil) {
        self.atStart = atStart
        self.atEnd = atEnd
        self.every = every
    }

    public init?(code: String) {
        self.init()
        for part in PlanWords.list(code, separators: ";,|/+") {
            switch PlanWords.squeeze(part) {
            case "start", "begin", "anfang", "beginn", "yes", "ja": atStart = true
            case "end", "ende", "schluss": atEnd = true
            case "both", "startend", "startandend", "beide", "anfangundende": atStart = true; atEnd = true
            case "none", "no", "nein", "keine": break
            default:
                let words = part.lowercased().split(separator: " ").map(String.init)
                guard words.count > 1, ["every", "alle", "jede"].contains(words[0]),
                      let interval = PlanDuration.parse(words.dropFirst().joined(separator: " "), bare: .minutes), interval.seconds >= 5
                else { return nil }
                every = interval.seconds
            }
        }
    }

    public var code: String {
        var parts: [String] = []
        if atStart { parts.append("start") }
        if atEnd { parts.append("end") }
        if let every { parts.append("every " + PlanDuration.code(every)) }
        return parts.isEmpty ? "none" : parts.joined(separator: ";")
    }
}

public enum Comparison: String, Codable, CaseIterable, Sendable {
    case atLeast = ">="
    case atMost = "<="
    case above = ">"
    case below = "<"
    case equal = "="
    case between

    static func read(_ text: String) -> Comparison? {
        switch text.trimmingCharacters(in: .whitespaces) {
        case ">=", "≥", "=>": return .atLeast
        case "<=", "≤", "=<": return .atMost
        case ">": return .above
        case "<": return .below
        case "=", "==": return .equal
        default: break
        }
        switch PlanWords.squeeze(text) {
        case "atleast", "min", "minimum", "mindestens", "from", "ab", "gte": return .atLeast
        case "atmost", "max", "maximum", "hoechstens", "upto", "bis", "by", "until", "maximal", "lte": return .atMost
        case "above", "over", "morethan", "ueber", "mehrals", "gt", "after", "nach": return .above
        case "below", "under", "lessthan", "unter", "wenigerals", "lt", "before", "vor": return .below
        case "equal", "equals", "is", "ist", "gleich", "eq": return .equal
        case "between", "range", "zwischen", "bereich", "in": return .between
        default: return nil
        }
    }

    func holds(_ value: Double, _ low: Double, _ high: Double?) -> Bool {
        switch self {
        case .atLeast: value >= low
        case .atMost: value <= low
        case .above: value > low
        case .below: value < low
        case .equal: abs(value - low) < 1e-6
        case .between: value >= min(low, high ?? low) && value <= max(low, high ?? low)
        }
    }
}

public enum TargetPeriod: String, Codable, CaseIterable, Sendable, PlanVocabulary {
    case day, week

    var aliases: [String] {
        switch self {
        case .day: ["daily", "perday", "tag", "taeglich", "protag"]
        case .week: ["weekly", "perweek", "woche", "woechentlich", "prowoche"]
        }
    }
}

public enum WeekKind: String, Codable, CaseIterable, Sendable, PlanVocabulary {
    case normal, easy, test

    var aliases: [String] {
        switch self {
        case .normal: ["build", "aufbau"]
        case .easy: ["deload", "recovery", "light", "entlastung", "erholung", "leicht"]
        case .test: ["benchmark", "testwoche"]
        }
    }

    public var title: String {
        switch self {
        case .normal: tr("Normal week", "Normale Woche")
        case .easy: tr("Easy week", "Leichte Woche")
        case .test: tr("Test week", "Testwoche")
        }
    }
}

public enum FactorKind: String, Codable, CaseIterable, Sendable, PlanVocabulary {
    case toggle, number, scale
    /// A clock time, for example of the last coffee.
    case time

    var aliases: [String] {
        switch self {
        case .toggle: ["yesno", "bool", "boolean", "check", "janein"]
        case .number: ["amount", "count", "zahl", "menge"]
        case .scale: ["rating", "skala", "bewertung"]
        case .time: ["clock", "clocktime", "uhrzeit", "zeit"]
        }
    }
}

public enum ExperimentDesign: String, Codable, CaseIterable, Sendable, PlanVocabulary {
    /// Some days without, then some days with.
    case beforeAfter = "before_after"
    /// A coin decides within every two days. Weekends and training then can't explain the difference.
    case alternate

    var aliases: [String] {
        switch self {
        case .beforeAfter: ["ab", "vorhernachher", "sequential"]
        case .alternate: ["alternating", "random", "randomized", "randomised", "coin", "zufall", "abwechselnd"]
        }
    }
}

/// Another app that is better at doing the session.
public enum PartnerApp: String, Codable, CaseIterable, Sendable {
    case george, maria, nina, serena, theo

    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}
