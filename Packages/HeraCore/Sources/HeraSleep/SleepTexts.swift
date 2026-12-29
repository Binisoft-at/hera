import Foundation
import HeraBase
internal import SerenaCore

/// The word next to the score. Serena's lines: 85, 70 and 55.
public enum SleepBand: String, Codable, CaseIterable, Sendable {
    case excellent, good, fair, low

    public init(score: Double) {
        switch ScoreLabel(score: Int(Stats.clamp(score.isFinite ? score : 0, 0, 100).rounded())) {
        case .excellent: self = .excellent
        case .good: self = .good
        case .fair: self = .fair
        case .poor: self = .low
        }
    }

    public var title: String {
        switch self {
        case .excellent: tr("Excellent", "Ausgezeichnet")
        case .good: tr("Good", "Gut")
        case .fair: tr("Fair", "Mittel")
        case .low: tr("Low", "Niedrig")
        }
    }
}

// MARK: - Need

public extension SleepNeedParts.Kind {
    var title: String {
        switch self {
        case .base: tr("Base", "Grundbedarf")
        case .training: "Training"
        case .payback: tr("Pay back debt", "Schlaf nachholen")
        case .naps: tr("Nap", "Nickerchen")
        case .rest: tr("Training, debt and naps", "Training, Rückstand, Nickerchen")
        }
    }
}

public extension SleepNeedParts {
    /// "8h base + 20m training + 25m to pay back debt − 20m nap = 8h 25m".
    var summary: String {
        let texts = parts.map { part -> String in
            let amount = HeraFormat.duration(minutes: Double(abs(part.minutes)))
            return switch part.kind {
            case .base: tr("\(amount) base", "\(amount) Grundbedarf")
            case .training: tr(" + \(amount) for training", " + \(amount) für Training")
            case .payback: tr(" + \(amount) to pay back debt", " + \(amount) zum Nachholen")
            case .naps: tr(" − \(amount) nap", " − \(amount) Nickerchen")
            case .rest: (part.minutes < 0 ? " − " : " + ") + amount
            }
        }
        guard texts.count > 1 else { return texts.joined() }
        return texts.joined() + " = " + HeraFormat.duration(minutes: Double(totalMinutes))
    }

    func explanation(of kind: Kind) -> String {
        switch kind {
        case .base where isSerenas == true:
            return tr("From Serena: she works it out from your goal there and your free days.", "Von Serena: aus deinem Ziel dort und deinen freien Tagen.")
        case .rest:
            return tr("From Serena: more for training and sleep debt, less for naps.", "Von Serena: mehr für Training und Schlafrückstand, weniger für Nickerchen.")
        case .base:
            let goal = HeraFormat.duration(minutes: Double(goalMinutes))
            if let freeDayMinutes, freeDayWeight > 0 {
                let free = HeraFormat.duration(minutes: Double(freeDayMinutes))
                return tr("Your goal of \(goal), blended with the \(free) you sleep on free days without an alarm (\(freeNights) nights).",
                          "Dein Ziel von \(goal), gemischt mit den \(free), die du an freien Tagen ohne Wecker schläfst (\(freeNights) Nächte).")
            }
            return nightsOfData < SleepNeed.personalMinimumNights
                ? tr("Your goal of \(goal). After two weeks Hera also looks at your free days.",
                     "Dein Ziel von \(goal). Nach zwei Wochen schaut Hera auch auf deine freien Tage.")
                : tr("Your goal of \(goal). Hera adjusts it once it knows a few free days without an alarm.",
                     "Dein Ziel von \(goal). Hera passt es an, sobald sie ein paar freie Tage ohne Wecker kennt.")
        case .training:
            return trainingFromExercise
                ? tr("You trained more than usual, so Hera plans a little more sleep.",
                     "Du hast mehr trainiert als sonst, darum plant Hera etwas mehr Schlaf ein.")
                : tr("You were more active than usual, so Hera plans a little more sleep.",
                     "Du warst aktiver als sonst, darum plant Hera etwas mehr Schlaf ein.")
        case .payback:
            let cap = HeraFormat.duration(minutes: Double(SleepNeed.paybackCapMinutes))
            return tr("A seventh of your sleep debt, at most \(cap). This way you pay it back over about a week.",
                      "Ein Siebtel deines Schlafrückstands, höchstens \(cap). So holst du ihn in etwa einer Woche auf.")
        case .naps:
            let cap = HeraFormat.duration(minutes: Double(SleepNeed.napCreditCapMinutes))
            return tr("Naps of the day before count in full, up to \(cap).",
                      "Nickerchen vom Tag davor zählen voll, bis zu \(cap).")
        }
    }
}

// MARK: - Bank and regularity

public extension SleepBank {
    var title: String {
        switch level {
        case .surplus: tr("A little ahead", "Etwas im Plus")
        case .balanced: tr("Balanced", "Ausgeglichen")
        case .low: tr("A little debt", "Wenig Rückstand")
        case .moderate: tr("Some debt", "Etwas Rückstand")
        case .high: tr("A lot of debt", "Viel Rückstand")
        }
    }

    var explanation: String {
        let debt = HeraFormat.duration(minutes: debtMinutes), extra = HeraFormat.duration(minutes: max(0, balanceMinutes))
        return switch level {
        case .surplus:
            tr("You slept \(extra) more than you need in the last nights. Sleep can't be stored for long, so this number stays small.",
               "Du hast in den letzten Nächten \(extra) mehr geschlafen, als du brauchst. Schlaf lässt sich nicht lange speichern, darum bleibt diese Zahl klein.")
        case .balanced:
            tr("In the last two weeks you slept what you need.", "In den letzten zwei Wochen hast du geschlafen, was du brauchst.")
        case .low:
            tr("You're \(debt) short. Two or three slightly earlier nights make up for it.",
               "Dir fehlen \(debt). Zwei, drei etwas frühere Nächte gleichen das aus.")
        case .moderate:
            tr("You're \(debt) short. Go to bed a little earlier for a few nights.",
               "Dir fehlen \(debt). Geh ein paar Nächte lang etwas früher ins Bett.")
        case .high:
            tr("You're \(debt) short. Several earlier nights this week do more than one long one.",
               "Dir fehlen \(debt). Mehrere frühere Nächte diese Woche bringen mehr als eine lange.")
        }
    }
}

public extension SleepRhythm.Level {
    var title: String {
        switch self {
        case .veryRegular: tr("Very regular", "Sehr regelmäßig")
        case .regular: tr("Regular", "Regelmäßig")
        case .somewhatIrregular: tr("Somewhat irregular", "Etwas unregelmäßig")
        case .irregular: tr("Irregular", "Unregelmäßig")
        }
    }
}

public extension SleepRhythm {
    /// The number and how much the times vary stand next to it, so they are not said again.
    var explanation: String {
        guard let level else {
            return tr("Hera compares each day with the next one. It needs \(Self.neededDayPairs) pairs of nights in a row and has \(dayPairs).",
                      "Hera vergleicht jeden Tag mit dem nächsten. Dafür braucht sie \(Self.neededDayPairs) Paare aufeinanderfolgender Nächte und hat \(dayPairs).")
        }
        return switch level {
        case .veryRegular: tr("That's more regular than most adults.", "Das ist regelmäßiger als bei den meisten Erwachsenen.")
        case .regular: tr("That's typical for adults.", "Das ist typisch für Erwachsene.")
        case .somewhatIrregular: tr("That's a little below the typical 81.", "Das liegt etwas unter den typischen 81.")
        case .irregular: tr("That's below the typical 81. Getting up at the same time is the easiest start.",
                            "Das liegt unter den typischen 81. Am leichtesten beginnst du mit einer festen Aufstehzeit.")
        }
    }
}

// MARK: - Tonight

public extension BedtimePlan {
    /// "Tonight you need 8h 25m. With 15m to fall asleep and getting up at 06:45, lights out is at 22:05."
    var explanation: String {
        let needed = HeraFormat.duration(minutes: Double(need.totalMinutes)), latency = HeraFormat.duration(minutes: latencyMinutes)
        let up = ClockTime(wake, timeZone: timeZone).text, out = ClockTime(lightsOut, timeZone: timeZone).text
        let start = ClockTime(windDown, timeZone: timeZone).text
        var text = tr("Tonight you need \(needed). With \(latency) to fall asleep and getting up at \(up), lights out is at \(out).",
                      "Heute brauchst du \(needed). Mit \(latency) zum Einschlafen und Aufstehen um \(up) heißt das: Licht aus um \(out).")
        if windDown < lightsOut {
            text += tr(" Start winding down at \(start).", " Ab \(start) lässt du es ruhiger angehen.")
        }
        return text
    }

    /// After midnight the evening is over, and the plan is about the night that is running.
    func title(now: Date) -> String {
        DayKey(now, timeZone: timeZone) == day ? tr("This night", "Diese Nacht") : tr("Tonight", "Heute Abend")
    }

    /// After lights out: how much sleep is still possible. nil before that, and once the night is over.
    func lateHint(now: Date) -> String? {
        let left = wake.timeIntervalSince(now) / 60 - latencyMinutes
        guard now > lightsOut, left > 0 else { return nil }
        let amount = HeraFormat.duration(minutes: left)
        return tr("If you turn off the lights now, you still get about \(amount).",
                  "Wenn du jetzt das Licht ausmachst, bekommst du noch etwa \(amount) Schlaf.")
    }
}

/// What the numbers are, for the info sheets.
public enum SleepAbout {
    public static var score: String { score(formula: SerenaFile.knownFormula) }

    static func score(formula: Int) -> String {
        func points(_ part: SleepDriver) -> String { HeraFormat.number(part.weight(formula: formula)) }
        return tr("The sleep score rates last night from 0 to 100. Duration counts \(points(.duration)) points, sleeping through \(points(.continuity)), timing \(points(.timing)), deep and REM sleep \(points(.depth)), falling asleep \(points(.latency)). When a part is unknown, the others share its points. Heart rate and HRV belong to Recovery and don't count here.",
                  "Der Schlafwert bewertet die letzte Nacht von 0 bis 100. Die Dauer zählt \(points(.duration)) Punkte, das Durchschlafen \(points(.continuity)), der Zeitpunkt \(points(.timing)), Tief- und REM-Schlaf \(points(.depth)), das Einschlafen \(points(.latency)). Ist ein Teil unbekannt, teilen sich die anderen seine Punkte. Puls und HRV gehören zur Erholung und zählen hier nicht.")
    }

    public static var need: String {
        tr("Your need starts with your goal. Free days without an alarm show how much sleep you take on your own, so they shape it over time. Unusually active days add a little, sleep debt adds a small part each night, and naps are taken off.",
           "Dein Bedarf beginnt mit deinem Ziel. Freie Tage ohne Wecker zeigen, wie viel du von selbst schläfst, darum prägen sie ihn mit der Zeit. Ungewöhnlich aktive Tage erhöhen ihn ein wenig, ein Schlafrückstand jede Nacht um einen kleinen Teil, Nickerchen werden abgezogen.")
    }

    public static var bank: String {
        tr("The sleep bank adds up the last 14 nights: slept, naps included, minus what you need. Last night counts fully, older nights less and less. Nights without data are skipped.",
           "Das Schlafkonto zählt die letzten 14 Nächte zusammen: geschlafen, mit Nickerchen, minus dem, was du brauchst. Die letzte Nacht zählt voll, ältere immer weniger. Nächte ohne Daten werden übersprungen.")
    }

    public static var regularity: String {
        tr("Regularity compares every moment with the same moment a day later: asleep both times, or awake both times? 100 means every day is the same. It isn't part of the sleep score.",
           "Der Schlafrhythmus vergleicht jeden Moment mit demselben Moment am nächsten Tag: beide Male geschlafen oder beide Male wach? 100 heißt, jeder Tag ist gleich. Er zählt nicht zum Schlafwert.")
    }
}

/// "23%" in English, "23 %" in German.
func percentText(_ value: Double) -> String { HeraFormat.number(value) + tr("%", "\u{00A0}%") }

extension String {
    /// "the timing" → "The timing"; `capitalized` would change every word.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
