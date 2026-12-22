import Foundation
import HeraBase

/// The words for a result. Nothing here is stored; everything is written in the app's language when it is shown.
public enum BioTexts {
    // MARK: Headline

    /// "≈ 23". nil without a number.
    public static func headline(_ result: BioAgeResult) -> String? { result.rounded.map { "≈ \($0)" } }

    /// "Likely between 20 and 26". Whole numbers, because the range itself is an estimate.
    public static func range(_ result: BioAgeResult) -> String? {
        guard let range = result.shownRange else { return nil }
        let low = HeraFormat.number(range.lowerBound), high = HeraFormat.number(range.upperBound)
        return tr("Likely between \(low) and \(high)", "Wahrscheinlich zwischen \(low) und \(high)")
    }

    /// "About 7 years younger than your age". When the lowest value of 18 is shown, it says so instead.
    public static func comparison(_ result: BioAgeResult) -> String? {
        comparison(result, age: tr("your age", "dein Alter"), realAge: tr("your real age", "dein echtes Alter"))
    }

    /// "About 7 years younger", for the place under the dial, where the own age is written already.
    public static func shortComparison(_ result: BioAgeResult) -> String? {
        guard let years = result.wholeYearsApart, let delta = result.delta, years > 0 else { return comparison(result) }
        let amount = years == 1 ? tr("1 year", "1 Jahr") : tr("\(years) years", "\(years) Jahre")
        return delta < 0 ? tr("About \(amount) younger", "Ungefähr \(amount) jünger") : tr("About \(amount) older", "Ungefähr \(amount) älter")
    }

    /// The same sentence for a picture the person shows to others: "About 7 years younger than my age".
    public static func ownComparison(_ result: BioAgeResult) -> String? {
        comparison(result, age: tr("my age", "mein Alter"), realAge: tr("my real age", "mein echtes Alter"))
    }

    private static func comparison(_ result: BioAgeResult, age word: String, realAge: String) -> String? {
        guard result.calendarAge != nil, result.heraAge != nil, let delta = result.delta else { return nil }
        guard let years = result.wholeYearsApart else { return tr("18 is the lowest value Hera shows", "18 ist der niedrigste Wert, den Hera zeigt") }
        if years == 0 { return tr("About \(realAge)", "Ungefähr \(realAge)") }
        if years == 1 {
            return delta < 0 ? tr("About 1 year younger than \(word)", "Ungefähr 1 Jahr jünger als \(word)")
                : tr("About 1 year older than \(word)", "Ungefähr 1 Jahr älter als \(word)")
        }
        return delta < 0 ? tr("About \(years) years younger than \(word)", "Ungefähr \(years) Jahre jünger als \(word)")
            : tr("About \(years) years older than \(word)", "Ungefähr \(years) Jahre älter als \(word)")
    }

    /// "−0.7 years", "typical" for less than 0.05, "–" when the item doesn't count.
    public static func years(_ years: Double?) -> String {
        guard let years, years.isFinite else { return "–" }
        guard abs(years) >= BioItem.typicalYears else { return tr("typical", "typisch") }
        return HeraFormat.signed(years, decimals: 1) + tr(" years", " Jahre")
    }

    /// "Confidence 62%: good".
    public static func confidence(_ result: BioAgeResult) -> String {
        let percent = percent(result.confidence)
        let word = result.confidenceLevel.title.lowercased()
        return tr("Confidence \(percent): \(word)", "Sicherheit \(percent): \(word)")
    }

    static func percent(_ value: Double) -> String { HeraFormat.number(value) + tr("%", "\u{00A0}%") }

    /// What to say when there is no number.
    public static func status(_ status: BioStatus) -> String? {
        switch status {
        case .ready: nil
        case .needsBirthDay: tr("Add your birthday first. Every value is compared with people of your age.",
                                "Trag zuerst deinen Geburtstag ein. Jeder Wert wird mit Menschen in deinem Alter verglichen.")
        case .tooYoung: tr("Biological Age starts at 18.", "Das biologische Alter gibt es ab 18.")
        case .pregnancy: tr("Biological Age takes a break during a pregnancy, because many values change.",
                            "In der Schwangerschaft macht das biologische Alter Pause, weil sich viele Werte ändern.")
        case .tooFewDays(let have, let need): tr("\(have) of \(need) days with your watch. After that you get your first number.",
                                                 "\(have) von \(need) Tagen mit deiner Uhr. Danach bekommst du deine erste Zahl.")
        case .tooLittleData: tr("Too little data for an honest number. Here is what helps most.",
                                "Noch zu wenig Daten für eine ehrliche Zahl. Das hilft am meisten.")
        case .unavailable: tr("Biological Age can’t be calculated right now. Please update Hera.",
                              "Das biologische Alter lässt sich gerade nicht berechnen. Bitte aktualisiere Hera.")
        }
    }

    // MARK: Pace

    /// "1.0×".
    public static func pace(_ pace: BioPace) -> String { HeraFormat.number(pace.shown, decimals: 1) + "×" }

    public static func paceMeaning(_ pace: BioPace) -> String {
        if pace.isSteady { return tr("Steady. Your habits are holding their level.", "Gleichmäßig. Deine Gewohnheiten halten ihr Niveau.") }
        // A direction, not a mark for the person.
        return pace.slope < 0 ? tr("Your habits are moving towards younger.", "Deine Gewohnheiten bewegen sich Richtung jünger.")
            : tr("Your habits are moving towards older.", "Deine Gewohnheiten bewegen sich Richtung älter.")
    }

    // MARK: Info sheet

    public static var meaning: String {
        tr("At which age does an average person of your sex have the same risk as you? That is your Biological Age. 0 years means you are typical for your age.",
           "In welchem Alter hat ein durchschnittlicher Mensch deines Geschlechts dasselbe Risiko wie du? Das ist dein biologisches Alter. 0 Jahre heißt: typisch für dein Alter.")
    }

    public static var limits: String {
        tr("It is an estimate from large studies, not a medical result and no forecast of how long you will live. Before about 30 it shows where habits lead, not what happens soon.",
           "Es ist eine Schätzung aus großen Studien, kein medizinischer Befund und keine Vorhersage, wie lange du lebst. Vor ungefähr 30 zeigt es, wohin Gewohnheiten führen, und nicht, was bald passiert.")
    }

    public static var paceInfo: String {
        tr("Pace shows where your habits are moving. 1.0× means you age with the calendar. It is not a measurement of ageing itself, and blood tests don’t count here.",
           "Das Tempo zeigt, wohin sich deine Gewohnheiten bewegen. 1,0× heißt, du alterst mit dem Kalender. Es misst nicht das Altern selbst, und Bluttests zählen hier nicht mit.")
    }

    /// Show this next to every new blood test.
    public static var labVariation: String {
        tr("Two blood tests three months apart can differ by about 3 years without any real change.",
           "Zwei Bluttests im Abstand von drei Monaten können um ungefähr 3 Jahre auseinanderliegen, ohne dass sich wirklich etwas geändert hat.")
    }

    /// For the first day, when another app showed a different age.
    public static var differsFromOtherApps: String {
        tr("Other apps show other numbers. Hera compares your blood with what is typical for your age, takes out what several values share, and shows how sure it is.",
           "Andere Apps zeigen andere Zahlen. Hera vergleicht dein Blut mit dem, was in deinem Alter typisch ist, rechnet Überschneidungen heraus und zeigt, wie sicher die Zahl ist.")
    }

    /// Above `support`.
    public static var supportTitle: String { tr("That sounds like a lot", "Das klingt nach viel") }

    /// Shown in a kind way after the hardest answers about stress, loneliness or support. No diagnosis.
    public static var support: String {
        tr("You don’t have to carry it alone. Talk to someone you trust or to your doctor. In Austria, 142 listens day and night, free of charge. In an emergency call 144.",
           "Du musst das nicht allein tragen. Sprich mit jemandem, dem du vertraust, oder mit deiner Ärztin oder deinem Arzt. In Österreich hört dir unter 142 rund um die Uhr kostenlos jemand zu. Im Notfall ruf 144.")
    }

    // MARK: What helps

    /// "Walk 2,000 more steps a day".
    public static func step(_ improvement: BioImprovement) -> String {
        let from = HeraFormat.number(improvement.from), to = HeraFormat.number(improvement.to)
        switch improvement.step {
        case .moreSteps: return tr("Walk 2,000 more steps a day", "Geh 2.000 Schritte mehr am Tag")
        case .moreEasyCardio: return tr("One more hour of easy cardio a week", "Eine Stunde mehr leichtes Cardio pro Woche")
        case .moreIntensity: return tr("15 more minutes of hard cardio a week", "15 Minuten mehr intensives Cardio pro Woche")
        case .moreStrength: return tr("40 minutes of strength training a week", "40 Minuten Krafttraining pro Woche")
        case .regularSleep: return tr("Go to bed and get up at steadier times", "Festere Zeiten fürs Schlafengehen und Aufstehen")
        case .smallerWaist: return tr("3 cm less around the waist", "3 cm weniger Taillenumfang")
        // Not "from 120 to 115": the average that counts here isn't the last reading people know.
        case .lowerBloodPressure:
            let less = HeraFormat.number(improvement.from - improvement.to)
            return tr("Upper blood pressure \(less)\u{00A0}mmHg lower", "Oberer Blutdruckwert \(less)\u{00A0}mmHg niedriger")
        case .lessAlcohol: return tr("Less alcohol: \(to) instead of \(from) g a day", "Weniger Alkohol: \(to) statt \(from) g am Tag")
        case .smokeFree: return tr("One year without cigarettes", "Ein Jahr ohne Zigaretten")
        }
    }

    /// "About 0.5 years less". Short, because the page says above the list that it is a comparison and never a promise.
    public static func effect(_ improvement: BioImprovement) -> String {
        let years = HeraFormat.number(abs(improvement.years), decimals: 1)
        return tr("About \(years) years less", "Ungefähr \(years) Jahre weniger")
    }

    // MARK: Why only this weight

    /// The reasons for an item's weight, one short line each.
    public static func weightReasons(_ detail: BioRowDetail) -> [String] {
        let item = detail.row.item
        guard item.isCounted else { return [] }
        var lines = [tr("\(percent(detail.countedShare * 100)) of what studies show counts here.",
                        "Hier zählen \(percent(detail.countedShare * 100)) von dem, was Studien zeigen.")]
        lines.append(evidence(item.credibility))
        if item.weight < 0.995 {
            let names = detail.overlapsWith.prefix(2).map { tr("“\($0.title)”", "„\($0.title)“") }.joined(separator: tr(" and ", " und "))
            let others = names.isEmpty ? tr("other values", "anderen Werten") : names
            let left = percent(item.weight * 100)
            lines.append(tr("Overlap with \(others): \(left) are left.", "Überschneidung mit \(others): \(left) bleiben übrig."))
        }
        if item.quality < 0.995 {
            let reason = item.status == .upToDate ? "" : " (\(item.status.title))"
            lines.append(tr("Your data count \(percent(item.quality * 100))\(reason).", "Deine Daten zählen zu \(percent(item.quality * 100))\(reason)."))
        }
        return lines
    }

    private static func evidence(_ credibility: Double) -> String {
        let share = percent(credibility * 100)
        switch credibility {
        case 0.95...: return tr("Very well supported (\(share)), not only by observation.", "Sehr gut belegt (\(share)), nicht nur durch Beobachtung.")
        case 0.65..<0.95: return tr("Well supported (\(share)): many studies find the same.", "Gut belegt (\(share)): Viele Studien finden dasselbe.")
        case 0.55..<0.65: return tr("Only observed (\(share)): healthy people often live like this anyway.",
                                    "Nur beobachtet (\(share)): Gesunde Menschen leben oft ohnehin so.")
        default: return tr("Weakly supported (\(share)): cause and effect are hard to tell apart.",
                           "Schwach belegt (\(share)): Ursache und Folge lassen sich schwer trennen.")
        }
    }

    // MARK: Lab values to check

    public static func rejected(_ value: BioRejectedValue, name: String) -> String {
        let number = HeraFormat.number(value.value, decimals: value.value < 10 ? 2 : 0)
        switch value.reason {
        case .otherUnit:
            let unit = value.likelyUnit ?? ""
            return tr("\(name) \(number) looks like \(unit). Please check the unit.", "\(name) \(number) sieht nach \(unit) aus. Bitte prüf die Einheit.")
        case .isRDWSD:
            return tr("\(number) looks like RDW-SD. Hera needs RDW-CV in percent.", "\(number) sieht nach RDW-SD aus. Hera braucht RDW-CV in Prozent.")
        case .outOfRange:
            return tr("\(name) \(number) can’t be right. Please check the value and its unit.", "\(name) \(number) kann nicht stimmen. Bitte prüf den Wert und die Einheit.")
        }
    }
}

private extension BioAgeResult {
    /// Whole years between the two ages. nil without a number, and where only the lowest value is shown.
    var wholeYearsApart: Int? {
        guard let age = calendarAge, let heraAge, let delta, age + delta >= BioAgeEngine.minimumAge else { return nil }
        return Int(abs(heraAge - age).rounded())
    }
}
