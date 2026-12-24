import Foundation
import HeraBase

/// One thing a person can show somebody else. Lab reports, the journal, notes, medicine, weight, and being sick or travelling
/// aren't in this list on purpose: what isn't here can't be sent.
public enum CircleTopic: String, CaseIterable, Sendable, Identifiable {
    /// Mind and Soul come from what somebody said about themselves, so they are never part of the Health Score's switch.
    case health, body, mind, soul
    case recovery, sleep, strain, stress, energy, nutrition
    case night, workouts, steps, heart
    case bioAge, goals

    public var id: String { rawValue }

    public enum Group: CaseIterable, Sendable { case health, scores, details, longTerm }

    public var group: Group {
        switch self {
        case .health, .body, .mind, .soul: .health
        case .recovery, .sleep, .strain, .stress, .energy, .nutrition: .scores
        case .night, .workouts, .steps, .heart: .details
        case .bioAge, .goals: .longTerm
        }
    }

    /// The daily numbers behind it. Night, workouts and goals have a part of their own in the card.
    public var metrics: [MetricID] {
        switch self {
        // Come with the Health Score (request 9). Until these cases exist, the switches aren't offered.
        case .health: [MetricID(rawValue: "healthScore")].compactMap { $0 }
        case .body: [MetricID(rawValue: "bodyScore")].compactMap { $0 }
        case .mind: [MetricID(rawValue: "mindScore")].compactMap { $0 }
        case .soul: [MetricID(rawValue: "soulScore")].compactMap { $0 }
        case .recovery: [.recovery]
        case .sleep: [.sleepScore]
        case .strain: [.strain]
        case .stress: [.stress]
        case .energy: [.energy]
        case .nutrition: [.nutrition]
        case .steps: [.steps]
        case .heart: [.restingHeartRate, .hrv]
        case .bioAge: [.biologicalAge]
        case .night, .workouts, .goals: []
        }
    }

    public var isOffered: Bool { !metrics.isEmpty || [.night, .workouts, .goals].contains(self) }
    static let allMetrics = Set(allCases.flatMap(\.metrics))
}

/// How far back somebody can look.
public enum CircleSpan: Int, Codable, CaseIterable, Sendable, Identifiable {
    case today = 1, week = 7, month = 30, quarter = 90
    public var id: Int { rawValue }
}

/// What one person gets to see. Everything is off until it is switched on.
public struct CircleChoice: Codable, Equatable, Sendable {
    public var topics: Set<CircleTopic>
    public var span: CircleSpan
    /// Keys of the goals, each picked by itself, because a name such as "Marathon" says something.
    public var goals: Set<String>

    public init(topics: Set<CircleTopic> = [], span: CircleSpan = .week, goals: Set<String> = []) {
        self.topics = topics
        self.span = span
        self.goals = goals
    }

    public static let nothing = CircleChoice()
    public var isEmpty: Bool { topics.isEmpty }

    private enum Keys: String, CodingKey { case topics, span, goals }

    /// A topic of a newer version is left out here and must stay left out: never guess what somebody wanted to share.
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        topics = Set((try box.decodeIfPresent([String].self, forKey: .topics) ?? []).compactMap(CircleTopic.init(rawValue:)))
        span = (try? box.decode(CircleSpan.self, forKey: .span)) ?? .today
        goals = Set(try box.decodeIfPresent([String].self, forKey: .goals) ?? [])
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Keys.self)
        try box.encode(topics.map(\.rawValue).sorted(), forKey: .topics)
        try box.encode(span, forKey: .span)
        try box.encode(goals.sorted(), forKey: .goals)
    }
}
