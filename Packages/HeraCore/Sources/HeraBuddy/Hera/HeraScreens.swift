import Foundation
import HeraBase

public extension BuddyScreen {
    static let home = BuddyScreen(rawValue: "home")
    static let strain = BuddyScreen(rawValue: "strain")
    static let recovery = BuddyScreen(rawValue: "recovery")
    static let sleep = BuddyScreen(rawValue: "sleep")
    static let stress = BuddyScreen(rawValue: "stress")
    static let energy = BuddyScreen(rawValue: "energy")
    static let nutrition = BuddyScreen(rawValue: "nutrition")
    static let journal = BuddyScreen(rawValue: "journal")
    static let fitness = BuddyScreen(rawValue: "fitness")
    static let biology = BuddyScreen(rawValue: "biology")
    static let labs = BuddyScreen(rawValue: "labs")
    static let programs = BuddyScreen(rawValue: "programs")
    static let health = BuddyScreen(rawValue: "health")

    /// All screens Hera has something to say on.
    static let hera: [BuddyScreen] = [.home, .strain, .recovery, .sleep, .stress, .energy, .nutrition, .journal, .fitness,
                                      .biology, .labs, .programs, .health]

    static func of(_ kind: ScoreKind) -> BuddyScreen {
        switch kind {
        case .strain: .strain
        case .recovery: .recovery
        case .sleep: .sleep
        case .stress: .stress
        case .energy: .energy
        case .nutrition: .nutrition
        }
    }

    /// Name of one of Hera's screens. Another app's screen shows its code.
    var heraTitle: String {
        switch self {
        case .home: tr("Home", "Start")
        case .strain: ScoreKind.strain.title
        case .recovery: ScoreKind.recovery.title
        case .sleep: ScoreKind.sleep.title
        case .stress: ScoreKind.stress.title
        case .energy: ScoreKind.energy.title
        case .nutrition: ScoreKind.nutrition.title
        case .journal: tr("Journal", "Journal")
        case .fitness: tr("Fitness", "Fitness")
        case .biology: tr("Biology", "Biologie")
        case .labs: tr("Lab values", "Laborwerte")
        case .programs: tr("Programs", "Programme")
        case .health: MetricID.healthScore.title
        default: rawValue
        }
    }
}

public extension BuddyTopic {
    // The briefings.
    static let morning = BuddyTopic(rawValue: "morning")
    static let midday = BuddyTopic(rawValue: "midday")
    static let evening = BuddyTopic(rawValue: "evening")
    static let night = BuddyTopic(rawValue: "night")
    /// The text for one screen.
    static let screen = BuddyTopic(rawValue: "screen")
    /// An answer in the chat.
    static let answer = BuddyTopic(rawValue: "answer")

    // Single insights.
    static let alert = BuddyTopic(rawValue: "alert")
    static let dayMode = BuddyTopic(rawValue: "dayMode")
    static let lastNight = BuddyTopic(rawValue: "lastNight")
    static let sleepBank = BuddyTopic(rawValue: "sleepBank")
    static let bedtime = BuddyTopic(rawValue: "bedtime")
    static let caffeine = BuddyTopic(rawValue: "caffeine")
    static let recovery = BuddyTopic(rawValue: "recovery")
    static let strain = BuddyTopic(rawValue: "strain")
    static let stress = BuddyTopic(rawValue: "stress")
    static let energy = BuddyTopic(rawValue: "energy")
    static let food = BuddyTopic(rawValue: "food")
    static let journal = BuddyTopic(rawValue: "journal")
    static let plan = BuddyTopic(rawValue: "plan")
    static let signals = BuddyTopic(rawValue: "signals")
    static let trend = BuddyTopic(rawValue: "trend")
    static let fitness = BuddyTopic(rawValue: "fitness")
    static let biologicalAge = BuddyTopic(rawValue: "biologicalAge")
    static let labs = BuddyTopic(rawValue: "labs")
    static let health = BuddyTopic(rawValue: "health")
}

/// Low, medium or high, the same everywhere: 0–33, 34–66, 67–100 of the rounded number (score spec 04).
enum ScoreBand {
    case low, medium, high

    init(_ value: Double) {
        switch value.rounded() {
        case ..<34: self = .low
        case ..<67: self = .medium
        default: self = .high
        }
    }
}

/// The word that goes with a score, and whether people would call it low or high.
struct ScoreWord {
    var text: String
    var isLow: Bool
    var isHigh: Bool

    /// "Deine Erholung ist mit 68 % hoch." Only German needs it. One of the words begins with "mit" itself.
    static func german(_ subject: String, _ value: String, _ word: String) -> String {
        word.hasPrefix("mit ") ? "\(subject) ist \(value), \(word)." : "\(subject) ist mit \(value) \(word)."
    }

    /// nil for strain: how much is right depends on the day's target.
    init?(_ kind: ScoreKind, _ value: Double) {
        switch kind {
        case .strain: return nil
        case .recovery, .stress, .energy:
            let band = ScoreBand(value)
            (isLow, isHigh) = (band == .low, band == .high)
            text = switch band {
            case .low: tr("low", "niedrig")
            case .medium: tr("medium", "mittel")
            case .high: tr("high", "hoch")
            }
        case .sleep, .nutrition:
            // The same borders and words as on the pages: `SleepBand` 85, 70, 55 and `NutritionBand` 80, 65, 50.
            let borders: [Double] = kind == .sleep ? [85, 70, 55] : [80, 65, 50]
            let step = borders.firstIndex { value.rounded() >= $0 } ?? 3
            (isLow, isHigh) = (step >= 2, step <= 1)
            text = [tr("excellent", "ausgezeichnet"), tr("good", "gut"), tr("fair", "mittel"),
                    kind == .sleep ? tr("low", "niedrig") : tr("with room to improve", "mit Luft nach oben")][step]
        }
    }
}
