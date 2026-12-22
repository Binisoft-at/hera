import Foundation
import HeraBase

/// Three quick questions in the morning, asked before the Recovery ring is shown so the number can't colour the answer.
/// Optional: a skipped check-in is missing, not neutral.
public struct CheckIn: Codable, Equatable, Sendable {
    public enum Item: String, Codable, CaseIterable, Sendable, Identifiable {
        case energy, body, mood

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .energy: tr("Energy", "Energie")
            case .body: tr("Body", "Körper")
            case .mood: tr("Mood", "Stimmung")
            }
        }

        public var question: String {
            switch self {
            case .energy: tr("How much energy do you have?", "Wie viel Energie hast du?")
            case .body: tr("How does your body feel?", "Wie fühlt sich dein Körper an?")
            case .mood: tr("How is your mood?", "Wie ist deine Stimmung?")
            }
        }

        /// The words at 1 and at 5.
        public var ends: (low: String, high: String) {
            switch self {
            case .energy: (tr("Empty", "Leer"), tr("Full", "Voll"))
            case .body: (tr("Heavy, sore", "Schwer, verspannt"), tr("Fresh", "Frisch"))
            case .mood: (tr("Low", "Schlecht"), tr("Great", "Sehr gut"))
            }
        }
    }

    public static let scale = 1...5

    /// 1…5, 5 = best. nil = not answered.
    public var energy: Int?
    public var body: Int?
    public var mood: Int?

    public init(energy: Int? = nil, body: Int? = nil, mood: Int? = nil) {
        self.energy = energy
        self.body = body
        self.mood = mood
    }

    public subscript(item: Item) -> Int? {
        get {
            switch item {
            case .energy: energy
            case .body: body
            case .mood: mood
            }
        }
        set {
            switch item {
            case .energy: energy = newValue
            case .body: body = newValue
            case .mood: mood = newValue
            }
        }
    }

    /// Mean of the answered questions; nil when nothing was answered.
    public var mean: Double? {
        Stats.mean(Item.allCases.compactMap { self[$0] }.filter(Self.scale.contains).map(Double.init))
    }

    /// A mood logged in Apple Health (−1…1) as an answer that is already filled in.
    public static func mood(fromValence valence: Double) -> Int? {
        guard valence.isFinite, (-1...1).contains(valence) else { return nil }
        return Int((3 + 2 * valence).rounded())
    }
}
