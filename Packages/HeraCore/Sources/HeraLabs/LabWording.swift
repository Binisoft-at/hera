import Foundation
import HeraBase

/// Where the person is, for the phone numbers in urgent texts. The app takes it from the device's region.
public enum LabRegion: String, Codable, Sendable {
    case austria, elsewhere

    public init(regionCode: String?) { self = regionCode?.uppercased() == "AT" ? .austria : .elsewhere }

    /// 1450, the Austrian health line for questions that are not an emergency. A second button under "contact".
    public var healthLine: String? { self == .austria ? "1450" : nil }

    /// The first one is for the call button.
    public var emergencyNumbers: [String] { self == .austria ? ["144", "112"] : ["112"] }
}

/// The fixed sentences about lab values. The buddy quotes them word for word and never softens them.
/// They name no disease, no probability and no dose, and never say that no doctor is needed.
public enum LabWording {
    public static var noRange: String { tr("No range in this report", "Kein Bereich im Befund") }

    public static var outsideRange: String {
        tr("Outside the range on your report. Discuss it with your doctor.",
           "Außerhalb des Bereichs in deinem Befund. Besprich es mit deiner Ärztin oder deinem Arzt.")
    }

    public static var insideButFlagged: String {
        tr("Inside your lab's range, but worth mentioning to your doctor.",
           "Im Bereich deines Labors. Erwähne den Wert trotzdem beim nächsten Arzttermin.")
    }

    /// Under an urgent value, without a day: it stands beside old values too. The banner says how soon.
    public static var farOutside: String {
        tr("Far outside the usual range. Show this value to a doctor.", "Weit außerhalb des üblichen Bereichs. Zeig diesen Wert einer Ärztin oder einem Arzt.")
    }

    public static func urgent(_ region: LabRegion = .austria) -> String {
        let numbers = region == .austria ? tr("144 (Austria) or 112", "144 (Österreich) oder 112") : "112"
        return tr("Contact a doctor today. This value is in a range that laboratories report by phone. If you feel unwell, for example "
                  + "chest pain, shortness of breath, fainting, confusion, palpitations or severe weakness, call \(numbers) now.",
                  "Kontaktiere heute noch eine Ärztin oder einen Arzt. Dieser Wert liegt in einem Bereich, den Labore telefonisch melden. "
                  + "Wenn es dir schlecht geht, etwa bei Brustschmerz, Atemnot, Ohnmacht, Verwirrtheit, Herzrasen oder starker Schwäche, "
                  + "ruf jetzt \(numbers).")
    }

    public static var contact: String {
        tr("Contact a doctor about this value. One result is a snapshot and is usually repeated first.",
           "Sprich mit einer Ärztin oder einem Arzt über diesen Wert. Ein einzelner Wert ist eine Momentaufnahme und wird meist zuerst wiederholt.")
    }

    /// NT-proBNP is raised by age, kidneys and long races too, so "today" depends on how the person feels.
    static var heartStrain: String {
        tr("Contact a doctor about this value. If you are short of breath or your legs are swollen, do it today.",
           "Sprich mit einer Ärztin oder einem Arzt über diesen Wert. Wenn du Atemnot oder geschwollene Beine hast, noch heute.")
    }

    static func past(_ day: DayKey, _ level: RedFlagLevel) -> String {
        let date = HeraFormat.day(day, withYear: true)
        let first = level == .urgent ? tr("This value from \(date) was far outside.", "Dieser Wert vom \(date) war weit außerhalb.")
            : tr("This value from \(date) stood out.", "Dieser Wert vom \(date) ist aufgefallen.")
        return first + " " + tr("Ask your doctor whether it was checked again.",
                                "Frag deine Ärztin oder deinen Arzt, ob er noch einmal kontrolliert wurde.")
    }

    /// Footer of every detail page.
    public static var footer: String {
        tr("Hera explains lab values. It does not diagnose and does not replace medical advice. The range on your report applies.",
           "Hera erklärt Laborwerte. Hera stellt keine Diagnosen und ersetzt keinen ärztlichen Rat. Es gilt der Bereich in deinem Befund.")
    }

    /// Under the tips.
    public static var tipsNote: String {
        tr("General information, not a treatment. Do not start or stop medicines because of a lab value.",
           "Allgemeine Information, keine Behandlung. Beginne oder beende keine Medikamente wegen eines Laborwerts.")
    }

    public static var computed: String { tr("Calculated by Hera", "Von Hera berechnet") }

    /// HbA1c when haemoglobin is below its range in the same sample.
    public static var hba1cUnreliable: String {
        tr("Your hemoglobin is low in the same sample. HbA1c is less reliable then.",
           "Dein Hämoglobin ist in derselben Probe niedrig. HbA1c ist dann weniger verlässlich.")
    }

    /// WHO: with raised CRP ferritin no longer shows the iron stores.
    public static var ferritinWithInflammation: String {
        tr("Your CRP is raised in the same sample. Ferritin reads too high then.", "Dein CRP ist in derselben Probe erhöht. Ferritin fällt dann zu hoch aus.")
    }

    public static var assumesFasting: String {
        tr("Assumes the sample was taken fasting.", "Setzt voraus, dass du bei der Abnahme nüchtern warst.")
    }

    /// Name, version and licence of the variation data, required by CC BY 4.0. Always a link to `variationSource`.
    public static var variationCredit: String {
        tr("Data on normal fluctuation: “Meaningful change” 1.0.0, CC BY 4.0", "Daten zur normalen Schwankung: „Meaningful change“ 1.0.0, CC BY 4.0")
    }
    public static let variationSource = URL(string: "https://github.com/caraulani/biological-variation")
}

/// The banner for a value that a doctor should see. Shown on the lab screen and on the review screen of an import, never as a push message.
public struct RedFlagBanner: Equatable, Sendable {
    public enum Timing: String, Codable, Sendable {
        /// The sample is at most 14 days old.
        case now
        /// Up to a year old and no newer result: "was it checked again?"
        case past
    }

    public enum Note: String, Codable, Sendable { case damagedSample, hardTraining, insideLabRange, personalTarget }

    public var markerId: String
    public var level: RedFlagLevel
    public var side: LabStatus.Flag.Side
    public var day: DayKey
    public var timing: Timing
    public var notes: [Note]

    /// Values that a damaged sample changes.
    private static let changedByHemolysis: Set<String> = ["potassium", "ldh", "ast", "iron", "magnesium", "phosphate"]
    /// A design choice: an imported report from three years ago must not say "today".
    static let freshDays = 14
    static let pastDays = 365

    /// nil when there is no flag or the sample is older than a year. Pass only the newest result of a marker: a newer one without a
    /// flag settles the old one. `hardTrainingBefore`: a strength or long endurance session in the five days before the sample.
    public init?(_ status: LabStatus, result: LabResult, day: DayKey, today: DayKey, hardTrainingBefore: Bool = false) {
        guard let flag = status.flag, let markerId = status.markerId, today - day <= RedFlagBanner.pastDays else { return nil }
        self.markerId = markerId
        level = flag.level
        side = flag.side
        self.day = day
        timing = today - day <= RedFlagBanner.freshDays ? .now : .past
        notes = []
        if result.issues.contains(.hemolysis), RedFlagBanner.changedByHemolysis.contains(markerId) { notes.append(.damagedSample) }
        if markerId == "ck", flag.side == .high, hardTrainingBefore { notes.append(.hardTraining) }
        // An urgent value is never explained away.
        if flag.level == .contact, status.source == .report, status.range == .inRange { notes.append(.insideLabRange) }
        if markerId == "inr" { notes.append(.personalTarget) }
    }

    public func text(_ region: LabRegion = .austria) -> String {
        if timing == .past { return LabWording.past(day, level) }
        if level == .contact { return LabWording.contact }
        return markerId == "nt_probnp" ? LabWording.heartStrain : LabWording.urgent(region)
    }

    public var noteTexts: [String] {
        notes.map { note in
            switch note {
            case .damagedSample:
                tr("The lab noted a damaged sample. The value may be wrong. Ask for a repeat, at once if it is far outside.",
                   "Das Labor hat eine beschädigte Probe vermerkt. Der Wert kann falsch sein. Lass ihn wiederholen, bei weit abweichenden Werten sofort.")
            case .hardTraining:
                tr("Hard training alone can raise this for days.", "Hartes Training allein kann diesen Wert tagelang erhöhen.")
            case .insideLabRange: LabWording.insideButFlagged
            case .personalTarget:
                tr("If you take blood thinners, your own target range applies.", "Wenn du Blutverdünner nimmst, gilt dein eigener Zielbereich.")
            }
        }
    }
}
