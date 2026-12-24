import Foundation
import HeraBase

/// A reason behind a score in words: what was measured, what is usual, and what that is linked with.
public struct DriverExplanation: Equatable, Sendable, Identifiable {
    /// `ScoreDriver.id`.
    public var id: String
    public var title: String
    /// "50 ms"; nil when it was not measured.
    public var value: String?
    /// "usually 43 ms"; nil when nothing is known.
    public var typical: String?
    /// The same with a sign instead of the word: "59 ms" next to "usually 58 ms".
    public var usual: Stat?
    public var detail: String

    public init(id: String, title: String, value: String? = nil, typical: String? = nil, usual: Stat? = nil, detail: String) {
        self.id = id
        self.title = title
        self.value = value
        self.typical = typical
        self.usual = usual
        self.detail = detail
    }
}

/// One reason with whole points, as shown in "Normal day 60 · Sleep +5 = 73".
public struct PointRow: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var points: Int

    public init(id: String, title: String, points: Int) {
        self.id = id
        self.title = title
        self.points = points
    }

    public var text: String { title + " " + HeraFormat.signed(Double(points)) }
}

enum Points {
    /// Whole points that add up exactly to `total`: round down, then give what is missing to the largest remainders.
    /// Plain rounding would show 5 + 4 + 3 for 12.7.
    static func whole(_ values: [Double], total: Int) -> [Int] {
        let values = values.map { $0.isFinite ? Stats.clamp($0, -1_000, 1_000) : 0 }
        var result = values.map { Int($0.rounded(.down)) }
        let missing = total - result.reduce(0, +)
        guard missing > 0 else { return result }
        let order = values.indices.sorted {
            let a = values[$0] - values[$0].rounded(.down), b = values[$1] - values[$1].rounded(.down)
            return a == b ? $0 < $1 : a > b
        }
        for index in order.prefix(missing) { result[index] += 1 }
        return result
    }

    /// The rows of a score, largest first. `base` is what the drivers start from.
    static func rows(_ score: ScoreResult, base: Double, title: (String) -> String) -> [PointRow] {
        guard let shown = score.rounded else { return [] }
        let points = whole(score.drivers.map(\.effect), total: shown - Int(base.rounded()))
        return zip(score.drivers, points).filter { $1 != 0 }
            .map { PointRow(id: $0.id, title: title($0.id), points: $1) }
            .sorted { abs($0.points) == abs($1.points) ? $0.id < $1.id : abs($0.points) > abs($1.points) }
    }

    static func line(_ score: ScoreResult, base: Double, baseTitle: String, rows: [PointRow]) -> String? {
        guard let shown = score.rounded else { return nil }
        return ([baseTitle + " " + HeraFormat.number(base.rounded())] + rows.map(\.text)).joined(separator: " · ")
            + " = " + HeraFormat.number(Double(shown))
    }
}

/// After the value, in the same words as next to a big number: "50 ms · usually 43 ms".
func usually(_ text: String) -> String { tr("usually \(text)", "sonst \(text)") }

/// "a, b and c".
func listed(_ items: [String]) -> String {
    guard let last = items.last, items.count > 1 else { return items.first ?? "" }
    return items.dropLast().joined(separator: ", ") + tr(" and ", " und ") + last
}

func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

// MARK: - Recovery

/// Everything Recovery can say about one of its parts. Codes, so a stored score can be explained in either language.
public enum RecoveryNote: String, Codable, CaseIterable, Sendable {
    case hrvHigher, hrvUsual, hrvLower, hrvSaturated, hrvFewReadings, hrvMissing, hrvTooNew
    case heartRateLower, heartRateUsual, heartRateHigher, heartRateFallback, heartRateMissing
    case weekHigher, weekLower, slightlyBetter, slightlyWorse
    case sleepBetter, sleepUsual, sleepWorse, sleepMissing
    case checkInBetter, checkInUsual, checkInWorse, checkInMissing
    case guardQuiet, breathingRaised, temperatureRaised, oxygenLow, guardMissing

    public var text: String {
        switch self {
        case .hrvHigher:
            tr("Higher than usual for you. That is linked with a rested body.",
               "Höher als bei dir üblich. Das passt zu einem ausgeruhten Körper.")
        case .hrvUsual, .heartRateUsual: tr("About as usual for you.", "Etwa wie bei dir üblich.")
        case .hrvLower:
            tr("Lower than usual for you. That is linked with hard training, alcohol, short sleep or a stressful day.",
               "Niedriger als bei dir üblich. Das passt zu hartem Training, Alkohol, wenig Schlaf oder einem anstrengenden Tag.")
        case .hrvSaturated:
            tr("Your heart rate was low as well. Trained people often show both together, so the low HRV counts only half.",
               "Dein Puls war auch niedrig. Bei trainierten Menschen kommt beides oft zusammen vor, darum zählt die niedrige HRV nur halb.")
        case .hrvFewReadings:
            tr("There were only a few HRV readings last night, so HRV counts less.",
               "Letzte Nacht gab es nur wenige HRV-Messungen, darum zählt HRV weniger.")
        case .hrvMissing:
            tr("No HRV reading last night. The other parts count more instead.",
               "Letzte Nacht gab es keine HRV-Messung. Dafür zählen die anderen Teile mehr.")
        case .hrvTooNew:
            tr("Hera needs three nights with this kind of HRV before it can compare.",
               "Hera braucht drei Nächte mit dieser Art von HRV, bevor sie vergleichen kann.")
        case .heartRateLower:
            tr("Lower than usual for you. That is linked with a rested body.",
               "Niedriger als bei dir üblich. Das passt zu einem ausgeruhten Körper.")
        case .heartRateHigher:
            tr("Higher than usual for you. That is linked with late meals, alcohol, heat, hard training or a body that needs rest.",
               "Höher als bei dir üblich. Das passt zu spätem Essen, Alkohol, Hitze, hartem Training oder einem Körper, der Ruhe braucht.")
        case .heartRateFallback:
            tr("The night has no heart rate, so Apple's resting heart rate stands in.",
               "Die Nacht hat keinen Puls, darum springt der Ruhepuls von Apple ein.")
        case .heartRateMissing:
            tr("No heart rate to compare last night. The other parts count more instead.",
               "Letzte Nacht gab es keinen vergleichbaren Puls. Dafür zählen die anderen Teile mehr.")
        case .weekHigher:
            tr("Over the last seven days it was higher than usual. The week counts 40%.",
               "In den letzten sieben Tagen war der Wert höher als üblich. Die Woche zählt 40\u{00A0}%.")
        case .weekLower:
            tr("Over the last seven days it was lower than usual. The week counts 40%.",
               "In den letzten sieben Tagen war der Wert niedriger als üblich. Die Woche zählt 40\u{00A0}%.")
        case .slightlyBetter: tr("A little better than usual for you, night and week together.", "Nacht und Woche zusammen etwas besser als bei dir üblich.")
        case .slightlyWorse: tr("A little worse than usual for you, night and week together.", "Nacht und Woche zusammen etwas schlechter als bei dir üblich.")
        case .sleepBetter: tr("Better than a normal good night.", "Besser als eine normale gute Nacht.")
        case .sleepUsual: tr("About like a normal good night.", "Etwa wie eine normale gute Nacht.")
        case .sleepWorse: tr("Below a normal good night.", "Schwächer als eine normale gute Nacht.")
        case .sleepMissing:
            tr("No Sleep score for last night. The other parts count more instead.",
               "Für letzte Nacht gibt es keinen Schlafwert. Dafür zählen die anderen Teile mehr.")
        case .checkInBetter: tr("You felt better than usual this morning.", "Du hast dich in der Früh besser gefühlt als sonst.")
        case .checkInUsual: tr("You felt about as usual this morning.", "Du hast dich in der Früh etwa wie sonst gefühlt.")
        case .checkInWorse: tr("You felt worse than usual this morning.", "Du hast dich in der Früh schlechter gefühlt als sonst.")
        case .checkInMissing:
            tr("Not answered. Three quick questions make Recovery more personal.",
               "Nicht beantwortet. Drei kurze Fragen machen die Erholung persönlicher.")
        case .guardQuiet:
            tr("Not clearly off your usual range, so it takes nothing away.",
               "Nicht deutlich außerhalb deines üblichen Bereichs, darum zieht es nichts ab.")
        case .breathingRaised:
            tr("Clearly higher than usual for you, so it takes points away. That is linked with heat, alcohol, altitude or a body that needs rest.",
               "Deutlich höher als bei dir üblich, darum zieht es Punkte ab. Das passt zu Hitze, Alkohol, Höhe oder einem Körper, der Ruhe braucht.")
        case .temperatureRaised:
            tr("Clearly higher than usual for you, so it takes points away. That is linked with a warm room, alcohol, late training, the monthly cycle or a body that needs rest.",
               "Deutlich höher als bei dir üblich, darum zieht es Punkte ab. Das passt zu einem warmen Zimmer, Alkohol, spätem Training, dem Monatszyklus oder einem Körper, der Ruhe braucht.")
        case .oxygenLow:
            tr("Lower than usual for you, so it takes points away. A loose watch or a cold wrist can lower the reading too.",
               "Niedriger als bei dir üblich, darum zieht es Punkte ab. Auch eine lockere Uhr oder ein kaltes Handgelenk kann die Messung drücken.")
        case .guardMissing:
            tr("Not measured last night, or fewer than seven nights to compare with.",
               "Letzte Nacht nicht gemessen, oder noch keine sieben Nächte zum Vergleichen.")
        }
    }
}

public extension RecoveryDriver {
    var title: String {
        switch self {
        case .checkIn: tr("Check-in", "Check-in")
        default: metric?.title ?? ""
        }
    }

    /// For the middle of a sentence.
    internal var nameInSentence: String {
        switch self {
        case .hrv: "HRV"
        case .sleepingHeartRate: tr("heart rate asleep", "Puls im Schlaf")
        case .restingHeartRate: tr("resting heart rate", "Ruhepuls")
        case .sleep: tr("sleep", "Schlaf")
        case .checkIn: tr("check-in", "Check-in")
        case .respiratoryRate: tr("breathing rate", "Atemfrequenz")
        case .wristTemperature: tr("wrist temperature", "Handgelenktemperatur")
        case .oxygen: tr("blood oxygen", "Blutsauerstoff")
        }
    }
}

public extension RecoveryDay {
    /// What there is to say about one driver, most important first.
    func notes(for driver: ScoreDriver) -> [RecoveryNote] {
        guard let id = RecoveryDriver(rawValue: driver.id) else { return [] }
        /// Half an SD is the smallest change worth a word.
        func direction(_ value: Double) -> Int { value >= 0.5 ? 1 : value <= -0.5 ? -1 : 0 }
        let reading = readings[driver.id]
        let night = direction(reading?.z ?? 0), week = direction((reading?.weekZ ?? 0) / 2)
        let weekNote: [RecoveryNote] = week != 0 && week != night ? [week > 0 ? .weekHigher : .weekLower] : []
        // Neither stands out alone, but together they moved the score. "As usual" next to "+3" would not fit.
        let together: RecoveryNote? = night == 0 && week == 0 && abs(driver.effect) >= 1.5 ? (driver.effect > 0 ? .slightlyBetter : .slightlyWorse) : nil
        switch id {
        case .hrv:
            guard driver.isAvailable else { return [hrvKind == nil ? .hrvMissing : .hrvTooNew] }
            return [night > 0 ? .hrvHigher : night < 0 ? .hrvLower : together ?? .hrvUsual] + weekNote
                + (isSaturated ? [.hrvSaturated] : []) + (hrvReadings <= 3 ? [.hrvFewReadings] : [])
        case .sleepingHeartRate, .restingHeartRate:
            guard driver.isAvailable else { return [.heartRateMissing] }
            return [night > 0 ? .heartRateHigher : night < 0 ? .heartRateLower : together ?? .heartRateUsual] + weekNote
                + (id == .restingHeartRate ? [.heartRateFallback] : [])
        case .sleep:
            guard let value = driver.value, let typical = driver.typical else { return [.sleepMissing] }
            let distance = direction((value - typical) / ReadinessConstants.Recovery.sleepSpread)
            return [distance > 0 ? .sleepBetter : distance < 0 ? .sleepWorse : .sleepUsual]
        case .checkIn:
            guard let value = driver.value, let typical = driver.typical else { return [.checkInMissing] }
            let distance = direction((value - typical) / ReadinessConstants.Recovery.checkInSpread)
            return [distance > 0 ? .checkInBetter : distance < 0 ? .checkInWorse : .checkInUsual]
        case .respiratoryRate, .wristTemperature, .oxygen:
            guard driver.isAvailable else { return [.guardMissing] }
            guard driver.effect < 0 else { return [.guardQuiet] }
            return [id == .respiratoryRate ? .breathingRaised : id == .wristTemperature ? .temperatureRaised : .oxygenLow]
        }
    }

    /// One entry per driver, in the order of the score.
    var explanations: [DriverExplanation] {
        score.drivers.compactMap { driver in
            guard let id = RecoveryDriver(rawValue: driver.id) else { return nil }
            func text(_ value: Double) -> String {
                guard let metric = id.metric else {
                    return HeraFormat.number(value, decimals: 1) + "/5"
                }
                return metric.text(value)
            }
            // Sleep is compared with a good night, which isn't the usual one for somebody who sleeps too little.
            let usual = driver.typical.map { Stat(id == .sleep ? .goodNight : .usual, text($0)) }
            let typical = usual.map { id == .sleep ? tr("good night \($0.value)", "gute Nacht \($0.value)") : usually($0.value) }
            return DriverExplanation(id: driver.id, title: id.title, value: driver.value.map(text), typical: typical, usual: usual,
                                     detail: notes(for: driver).map(\.text).joined(separator: " "))
        }
    }

    /// Whole points per driver, largest first. With 60 they add up to the shown number.
    var pointRows: [PointRow] {
        Points.rows(score, base: ReadinessConstants.Recovery.normal) { RecoveryDriver(rawValue: $0)?.title ?? "" }
    }

    /// "Normal day 60 · Heart rate asleep +5 · Sleep +5 · HRV asleep +3 = 73".
    var pointsLine: String? {
        Points.line(score, base: ReadinessConstants.Recovery.normal, baseTitle: tr("Normal day", "Normaler Tag"), rows: pointRows)
    }

    /// "Likely between 67 and 78."
    var likelyRange: String? {
        guard let low = score.low, let high = score.high else { return nil }
        let a = HeraFormat.number(low), b = HeraFormat.number(high)
        return tr("Likely between \(a) and \(b).", "Wahrscheinlich zwischen \(a) und \(b).")
    }

    /// One or two sentences for the top of the page. An offer, not an order.
    var summary: String {
        switch score.state {
        case .noData(let reason): return reason.text + "."
        case .tooEarly(let have, let need):
            return tr("Hera needs \(need) nights to compare with. \(have) of \(need) so far.",
                      "Hera braucht \(need) Nächte zum Vergleichen. Bisher \(have) von \(need).")
        default: break
        }
        switch band {
        case .high?:
            return tr("Your body looks well rested compared with your usual nights. A harder day fits well.",
                      "Dein Körper wirkt ausgeruht, verglichen mit deinen üblichen Nächten. Ein fordernder Tag passt gut.")
        case .medium?:
            return tr("Close to your usual. Go on as planned and see how you feel.",
                      "Nahe an deinem Üblichen. Mach weiter wie geplant und schau, wie du dich fühlst.")
        default:
            return tr("Your body shows more load than usual. A quieter day may suit you.",
                      "Dein Körper zeigt mehr Belastung als üblich. Ein ruhigerer Tag könnte dir guttun.")
        }
    }
}

// MARK: - Stress

/// Everything Stress can say about one of its parts.
public enum StressNote: String, Codable, CaseIterable, Sendable {
    case sleepCalmer, sleepUsual, sleepRestless, sleepFirst
    case heartRateLower, heartRateUsual, heartRateHigher
    case hrvHigher, hrvUsual, hrvLower, hrvMissing

    public var text: String {
        switch self {
        case .sleepCalmer: tr("Your body was calmer asleep than in your usual nights.", "Dein Körper war im Schlaf ruhiger als in deinen üblichen Nächten.")
        case .sleepUsual: tr("Your body was about as calm asleep as usual.", "Dein Körper war im Schlaf etwa so ruhig wie üblich.")
        case .sleepRestless:
            tr("Your body was more active asleep than in your usual nights. That is linked with late meals, alcohol, heat or hard training.",
               "Dein Körper war im Schlaf aktiver als in deinen üblichen Nächten. Das passt zu spätem Essen, Alkohol, Hitze oder hartem Training.")
        case .sleepFirst: tr("Sleep pulls the day's number down, because the body is calmest then.", "Schlaf zieht den Tageswert nach unten, weil der Körper da am ruhigsten ist.")
        case .heartRateLower: tr("Lower than usual while awake and still.", "Niedriger als üblich, wenn du wach und ruhig bist.")
        case .heartRateUsual, .hrvUsual: tr("About as usual while awake and still.", "Etwa wie üblich, wenn du wach und ruhig bist.")
        case .heartRateHigher:
            tr("Higher than usual while awake and still. Coffee, heat, food, talking and joy can do that too.",
               "Höher als üblich, wenn du wach und ruhig bist. Auch Kaffee, Hitze, Essen, Reden und Freude können dazu passen.")
        case .hrvHigher: tr("Higher than usual while awake and still. That is linked with a calm body.", "Höher als üblich, wenn du wach und ruhig bist. Das passt zu einem ruhigen Körper.")
        case .hrvLower: tr("Lower than usual while awake and still. That is linked with a more activated body.", "Niedriger als üblich, wenn du wach und ruhig bist. Das passt zu einem aktivierten Körper.")
        case .hrvMissing: tr("No comparable HRV reading, so heart rate counts alone.", "Keine vergleichbare HRV-Messung, darum zählt der Puls allein.")
        }
    }
}

public extension StressDriver {
    var title: String {
        switch self {
        case .sleep: tr("Asleep", "Im Schlaf")
        case .heartRate: tr("Heart rate at rest", "Puls in Ruhe")
        case .hrv: tr("HRV at rest", "HRV in Ruhe")
        }
    }
}

public extension StressDay {
    func note(for driver: ScoreDriver) -> StressNote? {
        guard let id = StressDriver(rawValue: driver.id) else { return nil }
        switch id {
        case .sleep:
            guard let value = driver.value, let typical = driver.typical else { return .sleepFirst }
            // Three points: smaller differences between nights are noise.
            return value - typical >= 3 ? .sleepRestless : value - typical <= -3 ? .sleepCalmer : .sleepUsual
        case .heartRate:
            guard let value = driver.value, let reference else { return nil }
            let distance = (value - reference.heartRate) / reference.heartRateSD
            return distance >= 0.5 ? .heartRateHigher : distance <= -0.5 ? .heartRateLower : .heartRateUsual
        case .hrv:
            guard driver.isAvailable, let value = driver.value, value > 0, let usual = reference?.hrv, let sd = reference?.hrvSD else { return .hrvMissing }
            let distance = (log(value) - usual) / sd
            return distance >= 0.5 ? .hrvHigher : distance <= -0.5 ? .hrvLower : .hrvUsual
        }
    }

    var explanations: [DriverExplanation] {
        score.drivers.compactMap { driver in
            guard let id = StressDriver(rawValue: driver.id) else { return nil }
            let text = { (value: Double) in id == .sleep ? HeraFormat.number(value) : driver.metric?.text(value) ?? "" }
            return DriverExplanation(id: driver.id, title: id.title, value: driver.value.map(text),
                                     typical: driver.typical.map { usually(text($0)) }, usual: driver.typical.map { Stat(.usual, text($0)) },
                                     detail: note(for: driver)?.text ?? "")
        }
    }

    var pointRows: [PointRow] {
        Points.rows(score, base: ReadinessConstants.Stress.quiet) { StressDriver(rawValue: $0)?.title ?? "" }
    }

    /// "Sitting quietly 25 · Asleep −6 · Heart rate at rest +4 = 23".
    var pointsLine: String? {
        Points.line(score, base: ReadinessConstants.Stress.quiet, baseTitle: tr("Sitting quietly", "Ruhig sitzen"), rows: pointRows)
    }

    /// One sentence for the card. About the body, never about feelings.
    var summary: String {
        if let gap { return gap.text }
        switch band {
        case .low?: return tr("Your body has been mostly calm.", "Dein Körper war überwiegend ruhig.")
        case .medium?: return tr("Your body has been somewhat activated.", "Dein Körper war etwas aktiviert.")
        default: return tr("Your body has been clearly activated. A few quiet minutes may help.", "Dein Körper war deutlich aktiviert. Ein paar ruhige Minuten könnten helfen.")
        }
    }

    /// "Measured 14h of 16h 30m."
    var measuredText: String {
        let measured = HeraFormat.duration(minutes: Double(measuredMinutes)), possible = HeraFormat.duration(minutes: Double(possibleMinutes))
        let text = tr("Measured \(measured) of \(possible).", "Gemessen: \(measured) von \(possible).")
        return isPartlyMeasured ? tr("Partly measured. ", "Teilweise gemessen. ") + text : text
    }

    /// For the explainer and the first look at the page.
    static var meaning: String {
        tr("Stress shows how activated your body is while you don't move, from heart rate and HRV. It says nothing about how you feel: coffee, heat, food, talking and joy show up here as well.",
           "Stress zeigt, wie aktiviert dein Körper ist, während du dich nicht bewegst, gemessen an Puls und HRV. Das sagt nichts darüber, wie du dich fühlst: Auch Kaffee, Hitze, Essen, Reden und Freude tauchen hier auf.")
    }
}

public extension MindfulEffect {
    /// "8 points lower in the half hour after than before."
    var text: String {
        let points = Int(abs(change).rounded())
        let count = tr(points == 1 ? "1 point" : "\(points) points", points == 1 ? "1 Punkt" : "\(points) Punkte")
        if points == 0 { return tr("Stress was the same in the half hours before and after.", "Der Stress war in der halben Stunde davor und danach gleich.") }
        return change < 0
            ? tr("Stress was \(count) lower in the half hour after than before.", "Der Stress war in der halben Stunde danach \(count) niedriger als davor.")
            : tr("Stress was \(count) higher in the half hour after than before.", "Der Stress war in der halben Stunde danach \(count) höher als davor.")
    }
}

// MARK: - Energy

public extension EnergyDriver {
    var title: String {
        switch self {
        case .charge: tr("Sleep", "Schlaf")
        case .awake: tr("Being awake", "Wach sein")
        case .strain: tr("Strain", "Belastung")
        case .stress: MetricID.daytimeStress.title
        case .focus: MetricID.focusUnits.title
        case .mindful: tr("Mindful minutes", "Achtsame Minuten")
        }
    }

    var detail: String {
        switch self {
        case .charge:
            tr("Only sleep really refills Energy. A restless night and owed sleep make it refill less.",
               "Nur Schlaf füllt die Energie richtig auf. In einer unruhigen Nacht und mit Schlafrückstand geht das langsamer.")
        case .awake:
            tr("Being awake uses Energy on its own: more while there is a lot, less near the bottom. Quiet rest slows it down.",
               "Wach sein braucht von selbst Energie: mehr, solange viel da ist, weniger gegen Ende. Ruhige Pausen bremsen das.")
        case .strain:
            tr("Movement and workouts use Energy in proportion to your Strain.",
               "Bewegung und Training brauchen Energie, im selben Maß wie deine Belastung.")
        case .stress:
            tr("Quiet time with an activated body uses more Energy than calm time.",
               "Ruhige Zeit mit aktiviertem Körper braucht mehr Energie als entspannte Zeit.")
        case .focus:
            LocalText("From Theo, as planned effort. It uses a little Energy and never counts as Stress.",
                      "Aus Theo, als geplanter Aufwand. Es braucht ein wenig Energie und zählt nie als Stress.",
                      alone: .init(.theo, "Planned effort. It uses a little Energy and never counts as Stress.",
                                   "Geplanter Aufwand. Es braucht ein wenig Energie und zählt nie als Stress.")).text
        case .mindful:
            tr("Short breaks give a little back, three points a day at most.",
               "Kurze Pausen geben ein wenig zurück, höchstens drei Punkte am Tag.")
        }
    }
}

public extension EnergyDay {
    var explanations: [DriverExplanation] {
        score.drivers.compactMap { driver in
            guard let id = EnergyDriver(rawValue: driver.id) else { return nil }
            let value = driver.value.map { value in
                id == .strain ? tr("+\(HeraFormat.number(value)) points", "+\(HeraFormat.number(value)) Punkte")
                    : id == .stress ? HeraFormat.number(value) : HeraFormat.duration(minutes: value)
            }
            return DriverExplanation(id: driver.id, title: id.title, value: value, detail: id.detail)
        }
    }

    /// Whole points since the start of last night, largest first.
    var pointRows: [PointRow] {
        Points.rows(score, base: curve.first?.value ?? 0) { EnergyDriver(rawValue: $0)?.title ?? "" }
    }

    var summary: String {
        guard score.value != nil else {
            return tr("Energy needs a night with sleep data.", "Energie braucht eine Nacht mit Schlafdaten.")
        }
        let text: String
        switch band {
        case .high?: text = tr("Plenty left.", "Noch viel da.")
        case .medium?: text = tr("Some left. Breaks slow the drain, sleep refills it.", "Noch etwas da. Pausen bremsen den Verbrauch, Schlaf füllt auf.")
        default: text = tr("Not much left. Normal in the evening; sleep refills it.", "Nicht mehr viel da. Am Abend ist das normal, Schlaf füllt auf.")
        }
        guard isEstimated else { return text }
        return text + " " + tr("Rough estimate: less than half of the last 24 hours was measured.",
                               "Grobe Schätzung: Weniger als die Hälfte der letzten 24 Stunden wurde gemessen.")
    }

    /// How Energy and Recovery differ, for both detail pages.
    static var meaning: String {
        tr("Recovery compares last night with your usual nights. Energy estimates what is left right now. It is a model, not a measurement.",
           "Erholung vergleicht die letzte Nacht mit deinen üblichen Nächten. Energie schätzt, was gerade noch da ist. Das ist ein Modell, keine Messung.")
    }
}

public extension EnergyForecast {
    var text: String {
        let percent = MetricID.energy.text(atBedtime)
        return tr("About \(percent) left at bedtime if the day goes on quietly.", "Zur Schlafenszeit sind noch etwa \(percent) da, wenn der Tag ruhig weitergeht.")
    }
}

// MARK: - Usual range

public extension UsualRange {
    /// "Heart rate asleep: 63 bpm, higher than your usual range (50–59 bpm)."
    func sentence(_ metric: MetricID) -> String {
        let title = metric.title
        guard let value, status != .noData else { return tr("\(title): no data.", "\(title): keine Daten.") }
        let shown = metric.text(value)
        guard status != .calibrating, let low, let high else {
            let need = ReadinessConstants.UsualRange.minimumDays
            return tr("\(title): \(shown). Hera knows \(min(days, need)) of the \(need) days it needs to compare.",
                      "\(title): \(shown). Hera kennt \(min(days, need)) von \(need) Tagen, die sie zum Vergleichen braucht.")
        }
        let range = HeraFormat.span(metric.text(low), metric.text(high))
        if case .clock = metric.info.format, status.isOutside {
            return status == .lower ? tr("\(title): \(shown), earlier than your usual range (\(range)).", "\(title): \(shown), früher als dein üblicher Bereich (\(range)).")
                : tr("\(title): \(shown), later than your usual range (\(range)).", "\(title): \(shown), später als dein üblicher Bereich (\(range)).")
        }
        switch status {
        case .lower: return tr("\(title): \(shown), lower than your usual range (\(range)).", "\(title): \(shown), niedriger als dein üblicher Bereich (\(range)).")
        case .higher: return tr("\(title): \(shown), higher than your usual range (\(range)).", "\(title): \(shown), höher als dein üblicher Bereich (\(range)).")
        default: return tr("\(title): \(shown), in your usual range (\(range)).", "\(title): \(shown), in deinem üblichen Bereich (\(range)).")
        }
    }

    /// What a value outside the range is linked with. nil inside the range.
    func background(_ metric: MetricID) -> String? {
        guard status.isOutside else { return nil }
        let isHigher = status == .higher
        switch metric {
        case .hrv:
            return isHigher
                ? tr("Linked with rest and calm days. More isn't always better.", "Passt zu Ruhe und entspannten Tagen. Mehr ist nicht immer besser.")
                : tr("Linked with hard training, alcohol, short sleep or a stressful day.", "Passt zu hartem Training, Alkohol, wenig Schlaf oder einem anstrengenden Tag.")
        case .sleepingHeartRate, .restingHeartRate:
            return isHigher
                ? tr("Linked with late meals, alcohol, heat, hard training or a body that needs rest.", "Passt zu spätem Essen, Alkohol, Hitze, hartem Training oder einem Körper, der Ruhe braucht.")
                : tr("Linked with rest and with getting fitter.", "Passt zu Ruhe und zu besserer Fitness.")
        case .daytimeHeartRate, .walkingHeartRate:
            return isHigher
                ? tr("Linked with coffee, heat, an active day or a body that needs rest.", "Passt zu Kaffee, Hitze, einem aktiven Tag oder einem Körper, der Ruhe braucht.")
                : tr("Linked with a calm day and with getting fitter.", "Passt zu einem ruhigen Tag und zu besserer Fitness.")
        case .respiratoryRate:
            return isHigher
                ? tr("Usually very steady. A rise is linked with heat, alcohol, altitude or a body that needs rest.", "Normalerweise sehr stabil. Ein Anstieg passt zu Hitze, Alkohol, Höhe oder einem Körper, der Ruhe braucht.")
                : tr("Usually very steady. A lower value is linked with calm, deep sleep.", "Normalerweise sehr stabil. Ein niedrigerer Wert passt zu ruhigem, tiefem Schlaf.")
        case .wristTemperature:
            return isHigher
                ? tr("Linked with a warm room, alcohol, late training, the monthly cycle or a body that needs rest.", "Passt zu einem warmen Zimmer, Alkohol, spätem Training, dem Monatszyklus oder einem Körper, der Ruhe braucht.")
                : tr("Linked with a cool room or a loose watch.", "Passt zu einem kühlen Zimmer oder einer lockeren Uhr.")
        case .oxygen:
            return isHigher
                ? tr("Nothing to do.", "Nichts zu tun.")
                : tr("Linked with altitude, a loose watch or a cold wrist. If it stays low, talk to your doctor.", "Passt zu Höhe, einer lockeren Uhr oder einem kalten Handgelenk. Bleibt es niedrig, sprich mit deiner Ärztin oder deinem Arzt.")
        case .timeAsleep:
            return isHigher
                ? tr("A longer night, often after short ones.", "Eine längere Nacht, oft nach kurzen.")
                : tr("A shorter night. An earlier evening can make up for it.", "Eine kürzere Nacht. Ein früherer Abend kann das ausgleichen.")
        case .deepMinutes:
            return isHigher
                ? tr("Often after a short night. A watch only estimates the stages.", "Oft nach einer kurzen Nacht. Eine Uhr schätzt die Schlafphasen nur.")
                : tr("Linked with late caffeine or a later bedtime. Single nights vary a lot, and a watch only estimates the stages.",
                     "Passt zu spätem Koffein oder einer späteren Schlafenszeit. Einzelne Nächte schwanken stark, und eine Uhr schätzt die Schlafphasen nur.")
        case .remMinutes:
            return isHigher
                ? tr("Often after short nights. A watch only estimates the stages.", "Oft nach kurzen Nächten. Eine Uhr schätzt die Schlafphasen nur.")
                : tr("Linked with getting up early or with alcohol. Single nights vary a lot, and a watch only estimates the stages.",
                     "Passt zu frühem Aufstehen oder Alkohol. Einzelne Nächte schwanken stark, und eine Uhr schätzt die Schlafphasen nur.")
        case .sleepLatency:
            return isHigher
                ? tr("Linked with late coffee or a busy head.", "Passt zu spätem Kaffee oder einem vollen Kopf.")
                : tr("Falling asleep very quickly can mean you are short on sleep.", "Sehr schnelles Einschlafen kann heißen, dass dir Schlaf fehlt.")
        case .bedtime, .wakeTime:
            return tr("Steady times go along with calmer nights. Half an hour earlier or later costs little.",
                      "Feste Zeiten gehen mit ruhigeren Nächten einher. Eine halbe Stunde früher oder später macht wenig aus.")
        default: return nil
        }
    }
}

// MARK: - Alerts

public extension BodyUpdate {
    var title: String? {
        switch level {
        case nil: nil
        case .notice?: tr("Two or more signals are off your usual", "Mehrere Signale sind anders als üblich")
        case .alert?, .strong?: tr("Your body is busy with something", "Dein Körper ist mit etwas beschäftigt")
        }
    }

    /// What was different, what that can go together with, and a question. Never names an illness.
    var text: String? {
        guard let level, let night else { return nil }
        let raised = night.moved.filter { $0 != .hrv }.map(\.nameInSentence)
        var parts: [String] = []
        if !raised.isEmpty {
            let names = capitalized(listed(raised))
            parts.append(raised.count == 1 ? tr("\(names) was higher than usual", "\(names) war höher als üblich")
                : tr("\(names) were higher than usual", "\(names) waren höher als üblich"))
        }
        if night.moved.contains(.hrv) {
            parts.append(parts.isEmpty ? tr("HRV was lower than usual", "HRV war niedriger als üblich") : tr("HRV was lower", "HRV war niedriger"))
        }
        let count = HeraFormat.number(Double(max(2, episode.highNights)))
        let nights = level == .alert ? tr(", \(count) nights in a row", ", \(count) Nächte hintereinander") : tr(" last night", ", letzte Nacht")
        var sentences = [listed(parts) + nights + "."]
        if !context.isEmpty {
            let names = listed(context.map(\.title))
            sentences.append(tr("That fits with \(names).", "Das passt zu: \(names)."))
        } else if level != .notice {
            sentences.append(tr("Such nights can come before feeling unwell, but also with alcohol, heat or hard training.",
                                "Solche Nächte kommen manchmal vor dem Krankwerden vor, aber auch bei Alkohol, Hitze oder hartem Training."))
        }
        if level != .notice {
            sentences.append(tr("Take it easy today. How do you feel? If you feel unwell, trust that, not the app.",
                                "Lass es heute ruhig angehen. Wie fühlst du dich? Wenn du dich nicht wohlfühlst, vertrau dem und nicht der App."))
        }
        return sentences.joined(separator: " ")
    }

    /// For the page behind the card.
    static var limits: String {
        tr("Hera compares heart rate, breathing, temperature and HRV with your usual nights. Mild infections often pass without a message, and a message often has a harmless reason.",
           "Hera vergleicht Puls, Atmung, Temperatur und HRV mit deinen üblichen Nächten. Leichte Infekte bleiben oft ohne Hinweis, und ein Hinweis hat oft einen harmlosen Grund.")
    }
}

public extension FatigueFlag {
    /// Comes from answers of the journal, so it never leaves the app, see `HeraSnapshot.forWidgets`.
    static var ratedLow: String { tr("you rated your mornings low", "du hast deine Morgen niedrig bewertet") }

    var title: String { tr("Signs of fatigue", "Anzeichen von Müdigkeit") }

    var text: String {
        typealias C = ReadinessConstants.Fatigue
        let isLoaded = (loadRatio ?? 0) > C.loadRatio, isTired = (checkIn ?? .infinity) <= C.checkIn
        var reasons: [String] = []
        if isLoaded { reasons.append(tr("your cardio load is well above usual", "deine Cardio-Belastung liegt deutlich über dem Üblichen")) }
        if isTired { reasons.append(Self.ratedLow) }
        return tr("For three days your HRV has been lower and your heart rate asleep higher than usual. At the same time \(listed(reasons)). One or two easier days may help. How do you feel?",
                  "Seit drei Tagen ist deine HRV niedriger und dein Puls im Schlaf höher als üblich. Dazu kommt: \(listed(reasons)). Ein, zwei leichtere Tage könnten helfen. Wie fühlst du dich?")
    }
}
