import Foundation

/// The six scores. There is exactly one number for each idea, everywhere in the app.
public enum ScoreKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case strain, recovery, sleep, stress, energy, nutrition

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .strain: tr("Strain", "Belastung")
        case .recovery: tr("Recovery", "Erholung")
        case .sleep: tr("Sleep", "Schlaf")
        case .stress: tr("Stress", "Stress")
        case .energy: tr("Energy", "Energie")
        case .nutrition: tr("Nutrition", "Ernährung")
        }
    }

    public var symbol: String {
        switch self {
        case .strain: "flame.fill"
        case .recovery: "heart.fill"
        case .sleep: "moon.fill"
        case .stress: "waveform.path.ecg"
        case .energy: "bolt.fill"
        case .nutrition: "leaf.fill"
        }
    }

    public var metric: MetricID {
        switch self {
        case .strain: .strain
        case .recovery: .recovery
        case .sleep: .sleepScore
        case .stress: .stress
        case .energy: .energy
        case .nutrition: .nutrition
        }
    }
}

/// How sure an engine is about its number.
public enum Confidence: String, Codable, Comparable, CaseIterable, Sendable {
    case low, medium, high

    public var title: String {
        switch self {
        case .low: tr("Rough estimate", "Grobe Schätzung")
        case .medium: tr("Fair", "Mittel")
        case .high: tr("Good", "Gut")
        }
    }

    public static func < (a: Confidence, b: Confidence) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

public enum NoDataReason: String, Codable, Sendable {
    /// Nothing recorded, or reading is not allowed. Apple Health doesn't tell apps which of the two it is.
    case nothingRecorded
    case noSleep, noHeartRate, noFoodLogged, noCalories, notEnoughHistory
    /// The night has only just begun. Its first hour is no short night.
    case nightRunning
    /// Stress compares quiet quarter hours, and today has too few of them so far.
    case fewQuietHours
    /// This device can't read Apple Health (Mac without a linked iPhone).
    case notOnThisDevice

    /// A watch or Mac with an older version still shows the rest when a newer iPhone knows more reasons.
    public init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .nothingRecorded
    }

    public var text: String {
        switch self {
        case .nothingRecorded: tr("Nothing recorded", "Nichts aufgezeichnet")
        case .noSleep: tr("No sleep recorded", "Kein Schlaf aufgezeichnet")
        case .noHeartRate: tr("No heart rate recorded", "Kein Puls aufgezeichnet")
        case .noFoodLogged: tr("No food logged", "Kein Essen eingetragen")
        case .noCalories: tr("No calories known", "Keine Kalorien bekannt")
        case .notEnoughHistory: tr("Not enough history yet", "Noch zu wenig Verlauf")
        case .nightRunning: tr("The night isn't over yet", "Die Nacht läuft noch")
        case .fewQuietHours: tr("Not enough quiet time yet", "Noch zu wenig Ruhezeit")
        case .notOnThisDevice: tr("Only on your iPhone", "Nur auf deinem iPhone")
        }
    }
}

/// What the number is worth right now. Every state has its own look, so an estimate never looks final.
public enum ScoreState: Codable, Equatable, Sendable {
    case ready
    /// Today is still running.
    case provisional
    /// No number yet: `have` of `need` nights or days.
    case tooEarly(have: Int, need: Int)
    /// A number, but the personal baseline is still short.
    case calibrating(have: Int, need: Int)
    /// A number without some of its inputs (driver ids).
    case partial(missing: [String])
    case noData(NoDataReason)

    public var hasNumber: Bool {
        switch self {
        case .ready, .provisional, .calibrating, .partial: true
        case .tooEarly, .noData: false
        }
    }
}

/// One reason behind a score. Holds codes and numbers only; the engine's module turns `id` into words.
public struct ScoreDriver: Codable, Equatable, Identifiable, Sendable {
    /// Stable code inside the engine, for example "hrv".
    public var id: String
    /// The metric that opens when the row is tapped.
    public var metric: MetricID?
    public var value: Double?
    /// The person's own usual value, in the unit of `value`.
    public var typical: Double?
    /// Points this driver added (+) or took away (−), compared with a normal day.
    public var effect: Double
    /// Share of the score, 0…1.
    public var weight: Double
    public var isAvailable: Bool

    public init(id: String, metric: MetricID? = nil, value: Double? = nil, typical: Double? = nil,
                effect: Double = 0, weight: Double = 0, isAvailable: Bool = true) {
        self.id = id
        self.metric = metric
        self.value = value
        self.typical = typical
        self.effect = effect
        self.weight = weight
        self.isAvailable = isAvailable
    }
}

/// The one result every view, widget, watch face and buddy answer reads. Nobody recomputes a score.
public struct ScoreResult: Codable, Equatable, Sendable {
    public var kind: ScoreKind
    /// 0…100, not rounded. nil when `state` has no number.
    public var value: Double?
    /// Likely range, when the engine knows one.
    public var low: Double?
    public var high: Double?
    public var state: ScoreState
    public var drivers: [ScoreDriver]
    public var confidence: Confidence
    /// For example "strain.v1". A finished day keeps the version it was scored with.
    public var engine: String

    public init(kind: ScoreKind, value: Double?, low: Double? = nil, high: Double? = nil, state: ScoreState,
                drivers: [ScoreDriver] = [], confidence: Confidence = .medium, engine: String) {
        self.kind = kind
        self.value = value
        self.low = low
        self.high = high
        self.state = state
        self.drivers = drivers
        self.confidence = confidence
        self.engine = engine
    }

    public static func missing(_ kind: ScoreKind, _ reason: NoDataReason, engine: String) -> ScoreResult {
        ScoreResult(kind: kind, value: nil, state: .noData(reason), confidence: .low, engine: engine)
    }

    /// The whole number people see. Rounded in this one place.
    public var rounded: Int? { value.map { Int($0.rounded()) } }
}

/// How Hera stands there right now. There is one picture for each. She only illustrates: what she shows is always written next to her as well.
public enum BuddyMood: String, Codable, CaseIterable, Sendable {
    /// Friendly and quiet. Most of the time.
    case idle
    /// The person opens a field or starts to write.
    case listening
    /// Only while a real request is running.
    case thinking
    /// One open hand towards what she explains.
    case explaining
    /// A small invitation to an optional next step.
    case encouraging
    /// Once and briefly, only after something was really saved or finished. Never because of a health value.
    case celebrating
    /// Closed eyes: the evening, the night, a quiet session.
    case resting
    /// Something is missing or contradicts itself.
    case uncertain
    /// A sensitive topic or a technical error: steady and calm.
    case supportive

    /// The pose she takes when a short gesture is over.
    public var afterwards: BuddyMood { self == .celebrating ? .idle : self }
}
