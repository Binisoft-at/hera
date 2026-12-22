import Foundation
import HeraBase

/// The days a row's number is made of, and the people it is compared with. Both come from here, next to the rules in
/// `BioSeries`, `BioReader` and `BioRun`, so a page can never tell another story than the calculation.
public extension BioAgeResult {
    /// "Average of 4 weeks up to 20 December". nil without a value.
    func window(of row: BioRow) -> String? {
        let item = row.item
        guard item.value != nil else { return nil }
        let end = date(BioWeek.dataEnd(for: week))
        switch item.basis {
        case .questionnaire:
            guard let day = item.day else { return tr("From your answers", "Aus deinen Antworten") }
            return tr("From your answers of \(date(day))", "Aus deinen Antworten vom \(date(day))")
        // A day without an entry is unknown and not a zero, so only the others count.
        case .foodLog, .journal:
            return tr("Average of the days with an entry, 4 weeks up to \(end)", "Schnitt der Tage mit Eintrag, 4 Wochen bis \(end)")
        case .sleepingHeartRate:
            return tr("Estimated from your pulse asleep, middle value of 4 weeks up to \(end)",
                      "Aus deinem Puls im Schlaf geschätzt, mittlerer Wert aus 4 Wochen bis \(end)")
        case .watch, .manual, nil:
            return measuredWindow(item, end)
        case .waist, .bodyFat:
            return item.day.map { tr("Measured on \(date($0))", "Gemessen am \(date($0))") }
        case .waistAndBodyFat:
            return item.day.map { tr("Measured on \(date($0)). Your body fat counts too.", "Gemessen am \(date($0)). Dein Körperfett zählt mit.") }
        case .bodyMassIndex:
            return item.day.map { tr("From your weight on \(date($0))", "Aus deinem Gewicht vom \(date($0))") }
        case .bloodTest, .apoB, .nonHDL, .ldl, .lipoproteinMass, .lipoproteinMolar:
            return item.day.map { tr("Blood test of \(date($0))", "Bluttest vom \(date($0))") }
        }
    }

    private func measuredWindow(_ item: BioItem, _ end: String) -> String? {
        switch item.id {
        case .sleepDuration, .steps: tr("Average of 4 weeks up to \(end)", "Schnitt aus 4 Wochen bis \(end)")
        case .sleepRegularity: tr("Worked out from 4 weeks up to \(end)", "Berechnet aus 4 Wochen bis \(end)")
        case .mvpa, .strength: tr("Per week, average of 4 weeks up to \(end)", "Pro Woche, Schnitt aus 4 Wochen bis \(end)")
        case .restingHR: middleOfFourWeeks(end)
        case .vo2max:
            // Estimates are rare. Without one in the four weeks the newest of three months stands alone.
            if let day = item.day, !BioWeek.window(for: week).contains(day) {
                tr("Latest estimate, \(date(day))", "Letzte Schätzung vom \(date(day))")
            } else {
                middleOfFourWeeks(end)
            }
        case .bloodPressure:
            // Readings of long ago: the three months that ended with the last one.
            if let day = item.day, day <= BioWeek.dataEnd(for: week) - BioQuality.freshDays {
                tr("Middle value of 3 months up to \(date(day))", "Mittlerer Wert aus 3 Monaten bis \(date(day))")
            } else {
                tr("Middle value of 3 months up to \(end)", "Mittlerer Wert aus 3 Monaten bis \(end)")
            }
        default: item.day.map { tr("Measured on \(date($0))", "Gemessen am \(date($0))") }
        }
    }

    private func middleOfFourWeeks(_ end: String) -> String {
        tr("Middle value of 4 weeks up to \(end)", "Mittlerer Wert aus 4 Wochen bis \(end)")
    }

    private func date(_ day: DayKey) -> String { HeraFormat.day(day, withYear: day.year != week.year) }

    /// Who the typical value of a row stands for. nil where nothing is typical: illnesses, parents, stress.
    func peers(of row: BioRow) -> BioPeers? {
        guard let age = calendarAge else { return nil }
        let sex = inputs.sex ?? inputs.answers.sex
        switch row.item.id {
        case .vo2max, .grip, .bloodPressure, .lipids, .hba1c: return .people(Self.band(age, upTo: 75), sex)
        case .phenoAge: return .people(Self.band(age, upTo: 80), sex)
        case .bodyComposition: return row.unit == .bodyMassIndex ? .adults : .people(Self.band(age, upTo: 75), sex)
        case .restingHR: return .sex(sex)
        case .steps: return .adultsLike(age: age)
        case .sleepDuration, .sleepRegularity, .mvpa, .strength, .nutrition, .lpa: return .adults
        case .smoking: return .neverSmoked
        case .alcohol: return .noAlcohol
        case .psychosocial, .history, .family: return nil
        }
    }

    /// The tables hold one value for every ten years of age and Hera reads between them, so the comparison is with the ten years
    /// around the person. The tables start in the middle of the twenties and end at `last`.
    private static func band(_ age: Double, upTo last: Double) -> ClosedRange<Int> {
        let middle = Int(Stats.clamp(age, 25, last).rounded())
        return (middle - 5)...(middle + 5)
    }
}

/// The people behind a typical value.
public enum BioPeers: Equatable, Sendable {
    /// nil: women and men, half each.
    case people(ClosedRange<Int>, BiologicalSex?)
    /// The same at every age.
    case sex(BiologicalSex?)
    /// Steps: the same for women and men, less from 55 on.
    case adultsLike(age: Double)
    /// One value for everybody.
    case adults
    case neverSmoked, noAlcohol

    /// "Compared with men aged 37 to 47."
    public var sentence: String {
        switch self {
        case .people(let ages, let sex):
            let (low, high) = (ages.lowerBound, ages.upperBound)
            return tr("Compared with \(Self.name(sex)) aged \(low) to \(high).", "Verglichen mit \(Self.dative(sex)) zwischen \(low) und \(high) Jahren.")
        case .sex(let sex): return tr("Compared with \(Self.name(sex)) of any age.", "Verglichen mit \(Self.dative(sex)) jeden Alters.")
        case .adultsLike(let age):
            if age < 55 { return tr("Compared with adults under 55.", "Verglichen mit Erwachsenen unter 55.") }
            return age >= 65 ? tr("Compared with adults from 65 on.", "Verglichen mit Erwachsenen ab 65.")
                : tr("Compared with adults between 55 and 65.", "Verglichen mit Erwachsenen zwischen 55 und 65.")
        case .adults: return tr("Compared with what is typical for adults, the same for every age and sex.",
                                "Verglichen mit dem, was für Erwachsene typisch ist, gleich für jedes Alter und Geschlecht.")
        case .neverSmoked: return tr("Compared with people who never smoked.", "Verglichen mit Menschen, die nie geraucht haben.")
        case .noAlcohol: return tr("Compared with people who don't drink alcohol.", "Verglichen mit Menschen, die keinen Alkohol trinken.")
        }
    }

    /// The heading next to the typical value: "Typical at your age".
    public var title: String {
        switch self {
        case .people, .adultsLike: tr("Typical at your age", "Typisch in deinem Alter")
        case .sex(let sex): tr("Typical for \(Self.name(sex))", "Typisch für \(Self.name(sex))")
        case .adults: tr("Typical for adults", "Typisch für Erwachsene")
        case .neverSmoked, .noAlcohol: tr("Compared with", "Verglichen mit")
        }
    }

    private static func name(_ sex: BiologicalSex?) -> String {
        switch sex {
        case .female: tr("women", "Frauen")
        case .male: tr("men", "Männer")
        case nil: tr("women and men", "Frauen und Männer")
        }
    }

    private static func dative(_ sex: BiologicalSex?) -> String {
        switch sex {
        case .female: "Frauen"
        case .male: "Männern"
        case nil: "Frauen und Männern"
        }
    }
}
