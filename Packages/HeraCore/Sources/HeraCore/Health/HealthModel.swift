import Foundation
import HeraBase

/// The three parts of the Health Score.
public enum HealthPillar: String, Codable, CaseIterable, Sendable, Identifiable {
    case body, mind, soul

    public var id: String { rawValue }
    public var title: String { metric.title }
    public var symbol: String { metric.symbol }

    public var metric: MetricID {
        switch self {
        case .body: .bodyScore
        case .mind: .mindScore
        case .soul: .soulScore
        }
    }

    /// Percent of the total.
    public var weight: Double { self == .body ? 40 : 30 }
    public var parts: [StandingPartID] { StandingPartID.allCases.filter { $0.pillar == self } }
}

public enum StandingPartID: String, Codable, CaseIterable, Sendable, Identifiable, CodingKeyRepresentable {
    case sleep, fitness, movement, nutrition, recovery, bodyValues, substances
    case wellbeing, stress, daylight
    case calm, connection, nature

    public var id: String { rawValue }

    public var pillar: HealthPillar {
        switch self {
        case .sleep, .fitness, .movement, .nutrition, .recovery, .bodyValues, .substances: .body
        case .wellbeing, .stress, .daylight: .mind
        case .calm, .connection, .nature: .soul
        }
    }

    /// Percent of its pillar.
    public var weight: Double {
        switch self {
        case .sleep: 25
        case .fitness: 20
        case .movement, .nutrition: 15
        case .recovery: 10
        case .bodyValues: 8
        case .substances: 7
        case .wellbeing: 55
        case .stress: 30
        case .daylight: 15
        case .calm: 45
        case .connection: 40
        case .nature: 15
        }
    }

    public var title: String {
        switch self {
        case .sleep: tr("Sleep", "Schlaf")
        case .fitness: tr("Fitness", "Fitness")
        case .movement: tr("Movement", "Bewegung")
        case .nutrition: tr("Nutrition", "Ernährung")
        case .recovery: tr("Recovery", "Erholung")
        case .bodyValues: tr("Body values", "Körperwerte")
        case .substances: tr("Alcohol and smoking", "Alkohol und Rauchen")
        case .wellbeing: tr("How you feel", "Wie du dich fühlst")
        case .stress: tr("Stress", "Stress")
        case .daylight: tr("Daylight", "Tageslicht")
        case .calm: tr("Calm and meaning", "Ruhe und Sinn")
        case .connection: tr("People", "Menschen")
        case .nature: tr("Nature", "Natur")
        }
    }

    public var symbol: String {
        switch self {
        case .sleep: "moon.fill"
        case .fitness: "lungs.fill"
        case .movement: "figure.walk"
        case .nutrition: "leaf.fill"
        case .recovery: "heart.fill"
        case .bodyValues: "scalemass"
        case .substances: "wineglass"
        case .wellbeing: "face.smiling"
        case .stress: "waveform.path.ecg"
        case .daylight: "sun.max.fill"
        case .calm: "wind"
        case .connection: "person.2.fill"
        case .nature: "tree"
        }
    }

    /// The page that shows the numbers behind it.
    public var metric: MetricID? {
        switch self {
        case .sleep: .sleepScore
        case .fitness: .vo2Max
        case .movement: .steps
        case .nutrition: .nutrition
        case .recovery: .recovery
        case .substances: .alcohol
        case .wellbeing: .mood
        case .stress: .stress
        case .daylight: .daylight
        case .calm: .mindfulMinutes
        case .bodyValues, .connection, .nature: nil
        }
    }
}

/// A score another app hands over instead of Hera's own part.
public enum SisterScoreKind: String, Codable, CaseIterable, Sendable, CodingKeyRepresentable {
    case mind, soul, fitness, nutrition

    public var app: SiblingApp {
        switch self {
        case .mind, .soul: .maria
        case .fitness: .george
        case .nutrition: .nina
        }
    }

    public var part: StandingPartID {
        switch self {
        case .mind: .wellbeing
        case .soul: .calm
        case .fitness: .fitness
        case .nutrition: .nutrition
        }
    }
}

public enum HealthSource: Codable, Equatable, Sendable {
    case hera, app(SiblingApp, day: DayKey)
}

/// One line below a part: what went in, ready to show. `value` in the unit of `metric`, or days a week.
public struct HealthMeasure: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case metric, daysPerWeek, minutesPerWeek, gramsPerWeek, points, answer }

    /// "vo2Max", "steps", "socialTime", "ldl", or the part id of the other app.
    public var id: String
    public var title: LocalText
    public var kind: Kind
    public var metric: MetricID?
    public var value: Double?
    /// 0…100.
    public var points: Double
    /// Of the part, 0…1.
    public var share: Double

    public init(id: String, title: LocalText, kind: Kind, metric: MetricID? = nil, value: Double? = nil, points: Double, share: Double) {
        self.id = id
        self.title = title
        self.kind = kind
        self.metric = metric
        self.value = value
        self.points = points
        self.share = share
    }
}

public struct StandingPart: Codable, Equatable, Sendable, Identifiable {
    public var id: StandingPartID
    /// nil when nothing is known.
    public var value: Double?
    /// How much of what it needs is known, 0…1.
    public var coverage: Double
    /// Effective share of the total, 0…1.
    public var share: Double
    public var source: HealthSource
    /// Hera's own result while another app owns the part. Only for `HealthSteps`, never shown.
    public var own: Double?
    public var measures: [HealthMeasure]

    public init(id: StandingPartID, value: Double? = nil, coverage: Double = 0, share: Double = 0, source: HealthSource = .hera, own: Double? = nil,
                measures: [HealthMeasure] = []) {
        self.id = id
        self.value = value
        self.coverage = coverage
        self.share = share
        self.source = source
        self.own = own
        self.measures = measures
    }
}

public struct PillarStanding: Codable, Equatable, Sendable, Identifiable {
    public var id: HealthPillar
    /// nil while too little is known.
    public var value: Double?
    public var coverage: Double
    /// How much of its weight counts in the total, 0…1. Grows with what is known.
    public var influence: Double
    public var parts: [StandingPart]

    public init(id: HealthPillar, value: Double? = nil, coverage: Double = 0, influence: Double = 0, parts: [StandingPart] = []) {
        self.id = id
        self.value = value
        self.coverage = coverage
        self.influence = influence
        self.parts = parts
    }
}

/// The Health Score as it stands on one day, from the six weeks before it. Unrounded.
public struct HealthStanding: Codable, Equatable, Sendable, Identifiable {
    public var day: DayKey
    public var engine: String
    public var value: Double?
    public var confidence: Confidence
    public var pillars: [PillarStanding]

    public init(day: DayKey, engine: String, value: Double? = nil, confidence: Confidence = .low, pillars: [PillarStanding] = []) {
        self.day = day
        self.engine = engine
        self.value = value
        self.confidence = confidence
        self.pillars = pillars
    }

    public var id: DayKey { day }
    public subscript(_ id: StandingPartID) -> StandingPart? { self[id.pillar]?.parts.first { $0.id == id } }
    public subscript(_ id: HealthPillar) -> PillarStanding? { pillars.first { $0.id == id } }
    public var word: HealthWord? { value.map(HealthWord.init) }
}

/// Never "your health is …": the word is about where the number stands.
public enum HealthWord: String, Codable, Sendable {
    case room, mixed, stable, strong

    /// The rounded value decides, so the word always fits the number next to it.
    public init(_ value: Double) {
        self = switch value.rounded() {
        case ..<50: .room
        case ..<70: .mixed
        case ..<85: .stable
        default: .strong
        }
    }

    public var title: String {
        switch self {
        case .room: tr("Room to grow", "Luft nach oben")
        case .mixed: tr("Mixed", "Gemischt")
        case .stable: tr("Stable", "Stabil")
        case .strong: tr("Strong", "Stark")
        }
    }
}

/// How many points of a change of the total come from one part.
public struct StandingChange: Equatable, Sendable, Identifiable {
    public var id: StandingPartID
    public var points: Double

    public init(id: StandingPartID, points: Double) {
        self.id = id
        self.points = points
    }
}

public enum HealthStepID: String, Codable, CaseIterable, Sendable {
    case sleep, steps, cardio, intensity, strength, food, lessAlcohol, smokeFree
    case stressDown, daylight
    case people, quiet, gratitude, nature
}

public enum HealthAction: Codable, Equatable, Sendable {
    case program(String), session, goal(MetricID, Double), question(String), sister(SiblingApp, URL), metric(MetricID), reminder(LocalText)
}

/// A suggestion of what to do next.
public struct HealthStep: Codable, Equatable, Sendable, Identifiable {
    public var id: HealthStepID
    public var part: StandingPartID
    public var title: LocalText
    public var text: LocalText
    /// Points of the total after four weeks.
    public var gain: Double
    /// The goal of the person it fits to.
    public var goal: LocalText?
    public var action: HealthAction

    public init(id: HealthStepID, part: StandingPartID, title: LocalText, text: LocalText, gain: Double, goal: LocalText? = nil, action: HealthAction) {
        self.id = id
        self.part = part
        self.title = title
        self.text = text
        self.gain = gain
        self.goal = goal
        self.action = action
    }
}

/// Everything the pages show: the newest 45 days with details, older ones only as series.
public struct HealthHistory: Codable, Equatable, Sendable {
    /// Without "local.", so the Mac gets it over the local link.
    public static let key = "health.standing"
    public static let empty = HealthHistory()

    public var engine: String
    /// Oldest first.
    public var standings: [HealthStanding]
    public var steps: [HealthStep]
    /// Without a total: days until there is one, when they go like the last ones. nil when nobody can say.
    public var daysToGo: Int?
    /// George's own Fitness Score, which is another number than the fitness part.
    public var fitness: FitnessState?
    /// The four metrics. Not coded here, they are stored with all other series.
    public var series: [MetricID: MetricSeries] = [:]

    private enum CodingKeys: String, CodingKey { case engine, standings, steps, daysToGo, fitness }

    public init(engine: String = "", standings: [HealthStanding] = [], steps: [HealthStep] = [], series: [MetricID: MetricSeries] = [:]) {
        self.engine = engine
        self.standings = standings
        self.steps = steps
        self.series = series
    }

    public var today: HealthStanding? { standings.last }
}

/// What the person decided about the Health Score. Part of `Person`, so it never leaves the device.
public struct HealthChoices: Codable, Equatable, Sendable {
    /// Raw values of `HealthPillar` and `StandingPartID`.
    public var leftOut: Set<String>
    /// Raw value of `HealthStepID` → the day until which it stays away.
    public var notNow: [String: DayKey]
    /// The steps of yesterday, so that the list stays calm.
    public var shown: [String]

    public init(leftOut: Set<String> = [], notNow: [String: DayKey] = [:], shown: [String] = []) {
        self.leftOut = leftOut
        self.notNow = notNow
        self.shown = shown
    }
}
