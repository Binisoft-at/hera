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

    /// "7 years younger", for the place under the ring. The "≈" stands next to the number already.
    public static func shortComparison(_ result: BioAgeResult) -> String? {
        guard let years = result.wholeYearsApart, let delta = result.delta else { return comparison(result) }
        if years == 0 { return tr("About your age", "Ungefähr dein Alter") }
        let amount = years == 1 ? tr("1 year", "1 Jahr") : tr("\(years) years", "\(years) Jahre")
        return delta < 0 ? tr("\(amount) younger", "\(amount) jünger") : tr("\(amount) older", "\(amount) älter")
    }

    /// "20–26", next to a word or a symbol that says what it is.
    public static func shortRange(_ result: BioAgeResult) -> String? {
        result.shownRange.map { HeraFormat.number($0.lowerBound) + "–" + HeraFormat.number($0.upperBound) }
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

    /// "−0.7 y", for the end of a row.
    public static func shortYears(_ years: Double?) -> String {
        guard let years, years.isFinite else { return "–" }
        guard abs(years) >= BioItem.typicalYears else { return tr("typical", "typisch") }
        return HeraFormat.signed(years, decimals: 1) + "\u{00A0}" + tr("y", "J.")
    }

    /// "Confidence 62%: good".
    public static func confidence(_ result: BioAgeResult) -> String {
        let percent = percent(result.confidence)
        let word = result.confidenceLevel.title.lowercased()
        return tr("Confidence \(percent): \(word)", "Sicherheit \(percent): \(word)")
    }

    static func percent(_ value: Double) -> String { HeraFormat.number(value) + tr("%", "\u{00A0}%") }

    /// The heading above `missing`, when there is no number.
    public static func missingTitle(_ status: BioStatus) -> String? {
        switch status {
        case .ready: nil
        case .needsBirthDay: tr("When is your birthday?", "Wann hast du Geburtstag?")
        case .tooYoung: tr("From 18 on", "Ab 18 Jahren")
        case .pregnancy: tr("Taking a break", "Macht gerade Pause")
        case .tooFewDays, .tooLittleData: tr("Your number is on its way", "Deine Zahl entsteht noch")
        case .unavailable: tr("Not available right now", "Gerade nicht verfügbar")
        }
    }

    /// Under the ring that already shows "9 of 14 days" or "28% of 40%": only what comes next.
    public static func missing(_ status: BioStatus) -> String? {
        switch status {
        case .needsBirthDay: tr("Every value is compared with people of your age.", "Jeder Wert wird mit Menschen in deinem Alter verglichen.")
        case .tooFewDays(let have, let need):
            need - have == 1 ? tr("Wear your watch for one more day, also at night.", "Trag deine Uhr noch einen Tag, auch in der Nacht.")
                : tr("Wear your watch for \(max(need - have, 0)) more days, also at night.", "Trag deine Uhr noch \(max(need - have, 0)) Tage, auch in der Nacht.")
        case .tooLittleData: tr("A little more data, then I can give you an honest number.", "Noch ein paar Daten, dann kann ich dir eine ehrliche Zahl zeigen.")
        case .tooYoung: tr("The studies behind it start at that age.", "Die Studien dahinter beginnen in diesem Alter.")
        case .pregnancy: tr("Many values change during a pregnancy, so Biological Age takes a break until then.",
                            "In der Schwangerschaft ändern sich viele Werte, deshalb pausiert das biologische Alter so lange.")
        case .unavailable: tr("Biological Age can’t be calculated right now. Please update Hera.",
                              "Das biologische Alter lässt sich gerade nicht berechnen. Bitte aktualisiere Hera.")
        case .ready: nil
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

    /// One word under the number: "slower" than the calendar.
    public static func paceWord(_ pace: BioPace) -> String {
        // "1.0× slower" would contradict itself.
        if pace.isSteady || abs(pace.shown - 1) < 0.05 { return tr("steady", "gleichmäßig") }
        return pace.shown < 1 ? tr("slower", "langsamer") : tr("faster", "schneller")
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
        let numbers = HelpNumbers.current
        var text = tr("You don’t have to carry it alone. Talk to someone you trust or to your doctor.",
                      "Du musst das nicht allein tragen. Sprich mit jemandem, dem du vertraust, oder mit deiner Ärztin oder deinem Arzt.")
        if let crisis = numbers.crisis, let place = numbers.place?.text {
            text += crisis.isFree ? tr(" \(place), \(crisis.number) listens day and night, free of charge.", " \(place) hört dir unter \(crisis.number) rund um die Uhr kostenlos jemand zu.")
                : tr(" \(place), \(crisis.number) listens day and night.", " \(place) hört dir unter \(crisis.number) rund um die Uhr jemand zu.")
        }
        return text + tr(" In an emergency call \(numbers.emergencyText).", " Im Notfall ruf \(numbers.emergencyText).")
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
