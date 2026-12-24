import Foundation
import HeraBase

/// The word for a day's strain.
public enum StrainLevel: String, Codable, CaseIterable, Sendable {
    case light, moderate, high, veryHigh

    public init(strain: Double) {
        self = switch strain.rounded() {
        case ..<25: .light
        case ..<50: .moderate
        case ..<75: .high
        default: .veryHigh
        }
    }

    public var title: String {
        switch self {
        case .light: tr("Light", "Leicht")
        case .moderate: tr("Moderate", "Moderat")
        case .high: tr("High", "Hoch")
        case .veryHigh: tr("Very high", "Sehr hoch")
        }
    }
}

/// Words for what the strain engine stores as codes.
public enum StrainText {
    /// The workout behind a driver, nil for everyday life and missing inputs.
    public static func workoutID(of driver: ScoreDriver) -> UUID? {
        let parts = driver.id.split(separator: ":")
        return parts.count == 3 && parts[0] == "workout" ? UUID(uuidString: String(parts[2])) : nil
    }

    /// "Run", "Everyday life", "Heart rate". `names` can hold the person's own workout names.
    public static func title(for driver: ScoreDriver, names: [UUID: String] = [:]) -> String {
        if let id = workoutID(of: driver), let name = names[id], !name.isEmpty { return name }
        return title(forID: driver.id)
    }

    public static func title(for part: StrainPart, names: [UUID: String] = [:]) -> String {
        if let id = part.workoutID, let name = names[id], !name.isEmpty { return name }
        return title(forID: part.id)
    }

    /// Also for the ids in `ScoreState.partial(missing:)`.
    public static func title(forID id: String) -> String {
        if id == StrainEngine.everydayID { return tr("Everyday life", "Alltag") }
        if id == StrainEngine.heartRateID { return tr("Heart rate", "Puls") }
        let parts = id.split(separator: ":")
        return (parts.count == 3 ? ActivityKind(rawValue: String(parts[1])) : nil)?.title ?? ActivityKind.other.title
    }

    /// Whole points per workout and for everyday life. They add up to the number in the ring.
    public static func points(in score: ScoreResult) -> [String: Int] {
        let parts = score.drivers.compactMap { driver in driver.isAvailable ? driver.value.map { (id: driver.id, share: $0) } : nil }
        guard let total = score.rounded else { return [:] }
        return Dictionary(zip(parts.map(\.id), Stats.whole(parts.map(\.share), total: total))) { a, _ in a }
    }

    /// "52 of 63".
    public static func value(for driver: ScoreDriver, in score: ScoreResult) -> String {
        guard driver.isAvailable, let share = driver.value else { return tr("Not recorded", "Nicht aufgezeichnet") }
        let points = HeraFormat.number(self.points(in: score)[driver.id].map(Double.init) ?? share)
        guard let total = score.value else { return points }
        return tr("\(points) of \(HeraFormat.number(total))", "\(points) von \(HeraFormat.number(total))")
    }

    /// "Likely between 63 and 77.", in the words of Recovery. nil when the range is so narrow that it says nothing new.
    public static func range(of score: ScoreResult) -> String? {
        guard score.value != nil, let low = score.low, let high = score.high, (high - low) / 2 >= 5 else { return nil }
        let a = HeraFormat.number(low), b = HeraFormat.number(high)
        return tr("Likely between \(a) and \(b).", "Wahrscheinlich zwischen \(a) und \(b).")
    }

    /// Why a workout's points are an estimate. nil when they are measured.
    public static func note(for part: StrainPart) -> String? {
        if part.setsSource == .duration { return tr("Sets estimated from the duration", "Sätze aus der Dauer geschätzt") }
        if part.setsSource == .count { return tr("Effort per set estimated", "Anstrengung pro Satz geschätzt") }
        guard part.isEstimated else { return nil }
        return part.isEveryday ? tr("Estimated from your movement", "Aus deiner Bewegung geschätzt")
            : tr("Estimated, heart rate is missing", "Geschätzt, der Puls fehlt")
    }
}

public extension StrainDay {
    /// What a part added, as a whole number that fits the other parts and the ring.
    func points(of part: StrainPart) -> Int { StrainText.points(in: score)[part.id] ?? Int(part.share.rounded()) }
}

public extension StrainTarget {
    /// One line under the range. Being below is never a problem.
    func text(points: Double) -> String {
        switch mode {
        case .sick: return tr("Paused while you're sick", "Pausiert, solange du krank bist")
        case .rest: return state(points: points) == .above
            ? tr("More than a rest day needs", "Mehr, als ein Ruhetag braucht") : tr("Rest day. Easy movement is enough.", "Ruhetag. Leichte Bewegung reicht.")
        case .normal, .travel: break
        }
        return switch state(points: points) {
        case .below: tr("Room to move", "Noch Luft nach oben")
        case .onTarget: tr("On target", "Im Zielbereich")
        case .above: tr("Above today's target", "Über dem heutigen Ziel")
        }
    }

    /// "About 43 min in zone 2 to get there".
    func hint(points: Double, sex: BiologicalSex?) -> String? {
        guard mode == .normal, let minutes = minutesToReach(points: points, sex: sex) else { return nil }
        let text = HeraFormat.duration(minutes: max(minutes, 1))
        return tr("About \(text) in zone 2 to reach your target", "Etwa \(text) in Zone 2 bis zu deinem Ziel")
    }

    /// "29–49%".
    var rangeText: String {
        "\(HeraFormat.number(low))–\(MetricID.strain.text(high))"
    }
}

public extension LoadStatus {
    var title: String {
        switch self {
        case .calibrating: tr("Calibrating", "Lernphase")
        case .noData: tr("Not enough data", "Zu wenig Daten")
        case .paused: tr("Paused", "Pausiert")
        case .peaking: tr("Peaking", "In Topform")
        case .easingOff: tr("Easing off", "Leichtere Woche")
        case .detraining: tr("Detraining", "Wenig Training")
        case .maintaining: tr("Maintaining", "Stabil")
        case .productive: tr("Productive", "Aufbauend")
        case .overreaching: tr("Overreaching", "Sehr viel auf einmal")
        case .high: tr("High", "Hoch")
        }
    }

    var explanation: String {
        switch self {
        case .calibrating: tr("Hera needs three weeks to know your usual week.", "Hera braucht drei Wochen, um deine übliche Woche zu kennen.")
        case .noData: tr("Not enough data this week.", "Diese Woche gibt es zu wenig Daten.")
        case .paused: tr("Paused while you're sick.", "Pausiert, solange du krank bist.")
        case .peaking: tr("Fresh after a hard block.", "Frisch nach einem harten Block.")
        case .easingOff: tr("A lighter week. Fine.", "Eine leichtere Woche. Passt.")
        case .detraining: tr("Well below your usual for over a week.", "Seit über einer Woche deutlich weniger als üblich.")
        case .maintaining: tr("Keeps what you have.", "Hält, was du hast.")
        case .productive: tr("A bit more than usual.", "Etwas mehr als üblich.")
        case .overreaching: tr("Much more than usual, and recovery is down.", "Viel mehr als üblich, und deine Erholung ist niedriger.")
        case .high: tr("Much more than usual.", "Viel mehr als üblich.")
        }
    }
}

public extension LoadSummary {
    /// The explanation, with the count while Hera is still learning.
    var text: String {
        if status == .calibrating {
            return tr("\(historyDays)/\(LoadEngine.daysNeeded) days", "\(historyDays)/\(LoadEngine.daysNeeded) Tage")
        }
        if status == .productive, let ratio, ratio > LoadEngine.highRatio {
            return tr("More than your usual week, but still a normal amount.", "Mehr als deine übliche Woche, aber noch eine normale Menge.")
        }
        return status.explanation
    }
}

public extension FreshnessState {
    var title: String {
        switch self {
        case .recovered: tr("Recovered", "Erholt")
        case .recovering: tr("Recovering", "Erholt sich")
        case .depleted: tr("Depleted", "Erschöpft")
        }
    }
}

public extension MuscleFreshness {
    /// "Recovered", or "80% in ≈ 20 h".
    var text: String {
        guard hoursUntilRecovered >= 0.5 else { return state.title }
        let hours = HeraFormat.number(hoursUntilRecovered)
        return tr("80% in ≈ \(hours) h", "80\u{00A0}% in ≈\u{00A0}\(hours) h")
    }
}

public extension WeeklySetsLevel {
    var title: String {
        switch self {
        case .belowMinimum: tr("Below minimum", "Unter dem Minimum")
        case .building: tr("Building", "Im Aufbau")
        case .onTarget: tr("On target", "Im Zielbereich")
        case .high: tr("High", "Viel")
        }
    }
}

public extension CardioFocus.Bucket {
    var title: String {
        switch self {
        case .lowAerobic: tr("Easy", "Locker")
        case .highAerobic: tr("Hard", "Intensiv")
        case .anaerobic: tr("Very hard", "Sehr intensiv")
        }
    }

    /// What would round the last weeks off when this bucket is the smallest.
    var hint: String {
        switch self {
        case .lowAerobic: tr("More easy minutes would round this off. You can talk while doing them.",
                             "Mehr lockere Minuten würden das abrunden. Dabei kannst du noch reden.")
        case .highAerobic: tr("A few faster minutes a week would round this off.", "Ein paar flottere Minuten pro Woche würden das abrunden.")
        case .anaerobic: tr("A few short, very hard minutes would round this off, if you like them.",
                            "Ein paar kurze, sehr intensive Minuten würden das abrunden, wenn du magst.")
        }
    }
}

public extension HeartRateRecovery.Level {
    var title: String {
        switch self {
        case .low: tr("Low", "Niedrig")
        case .fair: tr("Fair", "Mittel")
        case .good: tr("Good", "Gut")
        case .veryGood: tr("Very good", "Sehr gut")
        case .excellent: tr("Excellent", "Ausgezeichnet")
        }
    }

    /// Only for low values; nothing else needs a comment.
    var note: String? {
        self == .low ? tr("One low value means little. Talk to a doctor if it stays low.",
                          "Ein niedriger Wert sagt wenig. Sprich mit einer Ärztin oder einem Arzt, wenn er niedrig bleibt.") : nil
    }
}

public extension VO2MaxRating.Level {
    var title: String {
        switch self {
        case .low: tr("Low", "Niedrig")
        case .belowAverage: tr("Below average", "Unter dem Durchschnitt")
        case .fair: tr("Fair", "Mittel")
        case .good: tr("Good", "Gut")
        case .excellent: tr("Excellent", "Ausgezeichnet")
        case .superior: tr("Superior", "Überragend")
        }
    }
}

public extension VO2MaxRating {
    /// "Higher than 60% of people your age". The words stay plain: it is an estimate by the watch.
    var text: String {
        let share = MetricID.strain.text(percentile)
        return isBeyondTable ? tr("Higher than \(share) of people aged 70 to 79", "Höher als bei \(share) der 70- bis 79-Jährigen")
            : tr("Higher than \(share) of people your age", "Höher als bei \(share) der Menschen in deinem Alter")
    }
}

/// The texts behind the info buttons of this module.
public enum LoadInfo: String, CaseIterable, Identifiable, Sendable {
    case strain, target, zones, cardioLoad, muscularLoad, freshness, weeklySets, cardioFocus, heartRateRecovery, vo2Max

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .strain: tr("Strain", "Belastung")
        case .target: tr("Today's target", "Ziel für heute")
        case .zones: tr("Heart rate zones", "Pulszonen")
        case .cardioLoad: tr("Cardio Load", "Cardio-Belastung")
        case .muscularLoad: tr("Muscular Load", "Muskelbelastung")
        case .freshness: tr("Muscle freshness", "Muskelfrische")
        case .weeklySets: tr("Sets per week", "Sätze pro Woche")
        case .cardioFocus: tr("Cardio focus", "Cardio-Schwerpunkt")
        case .heartRateRecovery: tr("Heart rate recovery", "Puls-Erholung")
        case .vo2Max: "VO₂max"
        }
    }

    public var text: String {
        switch self {
        case .strain:
            tr("How much your heart and muscles worked today. Every minute with a raised pulse and movement adds points, harder minutes add more. Gym sets add points too. The closer you get to 100%, the more it takes. A raised pulse while you sit still counts as stress, not as strain.",
               "Wie viel dein Herz und deine Muskeln heute gearbeitet haben. Jede Minute mit erhöhtem Puls und Bewegung bringt Punkte, anstrengende Minuten mehr. Auch Sätze im Krafttraining zählen. Je näher du an 100\u{00A0}% kommst, desto mehr braucht es dafür. Erhöhter Puls im Sitzen zählt als Stress, nicht als Belastung.")
        case .target:
            tr("Based on your usual training day and today's recovery. Being below is fine.",
               "Beruht auf deinem üblichen Trainingstag und deiner heutigen Erholung. Darunter zu bleiben ist in Ordnung.")
        case .zones:
            tr("Zones are shares of the range between your resting and your max heart rate. Your max comes from your age and your hardest workouts, or from a test you enter.",
               "Die Zonen sind Anteile des Bereichs zwischen deinem Ruhepuls und deinem Maximalpuls. Der Maximalpuls kommt aus deinem Alter und deinen härtesten Trainings, oder aus einem Test, den du einträgst.")
        case .cardioLoad:
            tr("Your last 7 days compared with your usual week, which is the six weeks before. It describes your training. It does not predict injuries.",
               "Deine letzten 7 Tage im Vergleich mit deiner üblichen Woche, also den sechs Wochen davor. Sie beschreibt dein Training. Verletzungen sagt sie nicht voraus.")
        case .muscularLoad:
            tr("The same comparison for your muscles: gym sets, weighted by how hard they were, plus an estimate for other sports. Kilos are only shown, never scored.",
               "Derselbe Vergleich für deine Muskeln: Sätze im Krafttraining, gewichtet nach Anstrengung, dazu eine Schätzung für andere Sportarten. Kilos werden nur angezeigt, nie bewertet.")
        case .freshness:
            tr("An estimate from your logged sets. It cannot feel soreness. You can.",
               "Eine Schätzung aus deinen eingetragenen Sätzen. Muskelkater spürt sie nicht. Du schon.")
        case .weeklySets:
            tr("Hard sets per muscle in the last 7 days. A muscle that only helps gets half a set. Warm-ups and stretching don't count.",
               "Harte Sätze pro Muskel in den letzten 7 Tagen. Hilft ein Muskel nur mit, zählt ein halber Satz. Aufwärmen und Dehnen zählen nicht.")
        case .cardioFocus:
            tr("How your cardio minutes of the last four weeks are spread. Many endurance plans are about 80% easy. Your pulse reacts with a delay, so short sprints are undercounted.",
               "Wie sich deine Cardio-Minuten der letzten vier Wochen verteilen. Viele Ausdauerpläne sind zu etwa 80\u{00A0}% locker. Der Puls reagiert verzögert, darum zählen kurze Sprints zu wenig.")
        case .heartRateRecovery:
            tr("How many beats your pulse falls in the first minute after exercise. More is usually better. It depends on how hard you finished, so look at the trend.",
               "Um wie viele Schläge dein Puls in der ersten Minute nach dem Training fällt. Mehr ist meist besser. Es hängt davon ab, wie hart du aufgehört hast, also schau auf den Verlauf.")
        case .vo2Max:
            tr("How much oxygen your body can use at most. Your watch estimates it from outdoor walks, runs and hikes. Hera compares it with people of your sex and age.",
               "Wie viel Sauerstoff dein Körper höchstens nutzen kann. Deine Uhr schätzt das beim Gehen, Laufen und Wandern im Freien. Hera vergleicht es mit Menschen deines Geschlechts und Alters.")
        }
    }
}
