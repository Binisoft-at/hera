import Foundation
import HeraBase

/// "<0,5" is not 0.5: a value below or above what the method can measure is never treated as an exact number.
public enum LabQualifier: String, Codable, Sendable {
    case less = "<", greater = ">", about = "~"

    /// The limit isn't the value, so no optimal zone, no formula and no trend uses it.
    public var isCensored: Bool { self != .about }
}

/// The mark the laboratory printed beside a value.
public enum LabMark: String, Codable, Sendable {
    case high, low
    /// "*" or "!": outside, without a direction.
    case unclear
}

/// Where a number comes from. Stored as "printed" or the formula's id.
public enum LabOrigin: Equatable, Codable, Sendable {
    case printed
    case computed(String)

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = text == "printed" ? .printed : .computed(text)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .printed: try container.encode("printed")
        case .computed(let formula): try container.encode(formula)
        }
    }

    public var isComputed: Bool { self != .printed }
}

/// One line of a report, exactly as printed, plus the value in the marker's canonical unit.
public struct LabResult: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// nil = a test Hera doesn't know. It is kept and shown as printed, without a verdict.
    public var markerId: String?
    public var printedName: String
    /// Exactly as on paper: "<0,5", "1,02". Empty for calculated values, except eGFR, which keeps what the lab printed.
    public var printedValue: String
    /// The number in the printed unit. nil for a result in words.
    public var value: Double?
    public var qualifier: LabQualifier?
    /// As printed.
    public var unit: String?
    /// The value in the marker's canonical unit. nil when the unit is unknown.
    public var canonical: Double?
    /// The range printed on the report, in the printed unit.
    public var low: Double?
    public var high: Double?
    /// False after "<", ">", "unter", "über": then the limit itself is outside.
    public var lowInclusive: Bool
    public var highInclusive: Bool
    public var labMark: LabMark?
    /// A result in words ("negativ").
    public var textResult: String?
    /// The heading it stood under.
    public var section: String?
    public var note: String?
    public var issues: [LabIssue]
    public var origin: LabOrigin

    public init(id: UUID = UUID(), markerId: String?, printedName: String, printedValue: String = "", value: Double? = nil,
                qualifier: LabQualifier? = nil, unit: String? = nil, canonical: Double? = nil, low: Double? = nil,
                high: Double? = nil, lowInclusive: Bool = true, highInclusive: Bool = true, labMark: LabMark? = nil,
                textResult: String? = nil, section: String? = nil, note: String? = nil, issues: [LabIssue] = [],
                origin: LabOrigin = .printed) {
        self.id = id
        self.markerId = markerId
        self.printedName = printedName
        self.printedValue = printedValue
        self.value = value
        self.qualifier = qualifier
        self.unit = unit
        self.canonical = canonical
        self.low = low
        self.high = high
        self.lowInclusive = lowInclusive
        self.highInclusive = highInclusive
        self.labMark = labMark
        self.textResult = textResult
        self.section = section
        self.note = note
        self.issues = issues
        self.origin = origin
    }

    public var hasPrintedRange: Bool { low != nil || high != nil }

    /// The exact number in the canonical unit; nil for "<x", ">x" and results in words.
    public var exact: Double? { qualifier?.isCensored == true ? nil : canonical }

    enum CodingKeys: String, CodingKey {
        case id, markerId, printedName, printedValue, value, qualifier, unit, canonical, low, high, lowInclusive, highInclusive,
             labMark, textResult, section, note, issues, origin
    }

    /// Tolerant, so that a report saved by a newer version still opens in an older one.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        markerId = c.lenient(String.self, .markerId)
        printedName = c.lenient(String.self, .printedName) ?? ""
        printedValue = c.lenient(String.self, .printedValue) ?? ""
        value = c.lenient(Double.self, .value)
        // An unknown qualifier must not turn "<5" into 5, so this one is strict.
        qualifier = try c.decodeIfPresent(LabQualifier.self, forKey: .qualifier)
        unit = c.lenient(String.self, .unit)
        canonical = c.lenient(Double.self, .canonical)
        low = c.lenient(Double.self, .low)
        high = c.lenient(Double.self, .high)
        lowInclusive = c.lenient(Bool.self, .lowInclusive) ?? true
        highInclusive = c.lenient(Bool.self, .highInclusive) ?? true
        labMark = c.lenient(LabMark.self, .labMark)
        textResult = c.lenient(String.self, .textResult)
        section = c.lenient(String.self, .section)
        note = c.lenient(String.self, .note)
        issues = c.lenient(Tolerant<LabIssue>.self, .issues)?.elements ?? []
        origin = c.lenient(LabOrigin.self, .origin) ?? .printed
    }
}

/// One blood or urine sample from one laboratory.
public struct LabReport: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// The day the sample was taken.
    public var day: DayKey
    public var time: ClockTime?
    public var lab: String?
    /// nil = not known.
    public var fasting: Bool?
    public var results: [LabResult]
    /// Recognises the same file again. The file itself is only kept if the person wants that.
    public var sourceFileHash: String?

    public init(id: UUID = UUID(), day: DayKey, time: ClockTime? = nil, lab: String? = nil, fasting: Bool? = nil,
                results: [LabResult] = [], sourceFileHash: String? = nil) {
        self.id = id
        self.day = day
        self.time = time
        self.lab = lab
        self.fasting = fasting
        self.results = results
        self.sourceFileHash = sourceFileHash
    }
}

/// What the reader noticed about a line. Codes are stored; `text` explains them on the review screen.
public enum LabIssue: String, Codable, CaseIterable, Sendable {
    case unknownMarker, urineAnalyteNotSupported
    /// The printed name isn't quite one Hera knows. She or a model matched it, and unit and value agree.
    case nameMatched
    case valueMissing, unreadableNumber, severalNumbers, valueOrLimit, brokenNumber, wordsBeforeValue, unreadRemainder
    case ambiguousSeparator, unitMissing, unknownUnit, unitInferred, unitDoubtful, feuOrDdu, ureaOrBun
    case implausible, flagDisagrees, hemolysis, rangeNeedsSex, rangeUnclear, earlierValuesIgnored, notInSource
    case joinedLines, repeated, otherDay

    /// Something the person should compare with the paper. Everything else is only a note.
    public var isDoubt: Bool { cost > 0 }

    /// How much of the confidence it takes away. Confidence starts at 1. A design choice: the size
    /// decides whether a row is ticked, needs a tap or stays unticked (`LabDraftRow.Review`). `unitDoubtful`, `ureaOrBun` and `feuOrDdu` are
    /// just large enough to need a tap; `notInSource` is never ticked.
    var cost: Double {
        switch self {
        // A test Hera doesn't know is kept as printed. There is nothing the person has to do.
        case .unknownMarker, .urineAnalyteNotSupported, .nameMatched, .earlierValuesIgnored: 0
        case .valueMissing, .unreadableNumber, .notInSource: 1
        case .repeated: 0.6
        case .severalNumbers, .unitMissing, .unknownUnit, .otherDay: 0.5
        case .implausible, .brokenNumber, .hemolysis, .unitDoubtful, .ureaOrBun: 0.4
        case .unitInferred, .flagDisagrees, .valueOrLimit: 0.3
        case .ambiguousSeparator, .wordsBeforeValue, .feuOrDdu, .rangeNeedsSex, .rangeUnclear, .joinedLines: 0.2
        case .unreadRemainder: 0.1
        }
    }

    public var text: String {
        switch self {
        case .unknownMarker: tr("This test isn't in Hera's list. It is kept as printed.",
                                "Dieser Test steht nicht in Heras Liste. Er bleibt so, wie er gedruckt ist.")
        case .urineAnalyteNotSupported: tr("Hera knows this test only in blood. The value is kept as printed.",
                                           "Diesen Test kennt Hera nur im Blut. Der Wert bleibt so, wie er gedruckt ist.")
        case .nameMatched: tr("Matched by Hera. Tap the row if that isn't right.",
                              "Von Hera zugeordnet. Tipp auf die Zeile, wenn das nicht stimmt.")
        case .valueMissing: tr("No value found, only a range or a name.", "Kein Wert gefunden, nur ein Bereich oder ein Name.")
        case .unreadableNumber: tr("The number can't be read.", "Die Zahl ist nicht lesbar.")
        case .severalNumbers: tr("Several numbers in this line. Which one is the result?",
                                 "Mehrere Zahlen in dieser Zeile. Welche ist das Ergebnis?")
        case .valueOrLimit: tr("This can be the result or only the limit.", "Das kann der Wert sein oder nur die Grenze.")
        case .brokenNumber: tr("A comma or a digit may be missing. Please compare with the report.",
                               "Vielleicht fehlt ein Komma oder eine Ziffer. Vergleiche bitte mit dem Befund.")
        case .wordsBeforeValue: tr("There are unread words before the value.", "Vor dem Wert stehen Wörter, die nicht gelesen wurden.")
        case .unreadRemainder: tr("Part of the line was not read.", "Ein Teil der Zeile wurde nicht gelesen.")
        case .ambiguousSeparator: tr("Is the point or comma a decimal sign or a thousands separator?",
                                     "Ist der Punkt oder Beistrich hier ein Dezimalzeichen, oder trennt er Tausender?")
        case .unitMissing: tr("The unit is missing.", "Die Einheit fehlt.")
        case .unknownUnit: tr("This unit doesn't belong to this test.", "Diese Einheit passt nicht zu diesem Test.")
        case .unitInferred: tr("The unit was not printed. Hera took it from the range.",
                               "Die Einheit war nicht gedruckt. Hera hat sie aus dem Bereich abgeleitet.")
        case .unitDoubtful: tr("The printed range fits another unit better. Please check the unit.",
                               "Der gedruckte Bereich passt besser zu einer anderen Einheit. Bitte prüf die Einheit.")
        case .feuOrDdu: tr("FEU or DDU? The report doesn't say. Hera assumes FEU; DDU counts double.",
                           "FEU oder DDU? Das steht nicht im Befund. Hera nimmt FEU an, DDU zählt doppelt.")
        case .ureaOrBun: tr("Urea or urea nitrogen (BUN)? The name and the range don't match.",
                            "Harnstoff oder Harnstoff-Stickstoff (BUN)? Name und Bereich passen nicht zusammen.")
        case .implausible: tr("This value is very unusual. Is it right?", "Dieser Wert ist sehr ungewöhnlich. Stimmt er?")
        case .flagDisagrees: tr("The lab's mark doesn't match its range. Please compare the numbers.",
                                "Die Markierung des Labors passt nicht zum Bereich. Bitte vergleich die Zahlen.")
        case .hemolysis: tr("The lab noted a damaged sample. The value may be wrong.",
                            "Das Labor hat eine beschädigte Probe vermerkt. Der Wert kann falsch sein.")
        case .rangeNeedsSex: tr("The range differs for women and men. Add your sex in the profile.",
                                "Der Bereich ist für Frauen und Männer verschieden. Ergänze dein Geschlecht im Profil.")
        case .rangeUnclear: tr("Hera can't tell which printed range is yours. Please enter it.",
                               "Hera erkennt nicht, welcher gedruckte Bereich für dich gilt. Bitte trag ihn ein.")
        case .earlierValuesIgnored: tr("Earlier results in this line were left out.",
                                       "Frühere Ergebnisse in dieser Zeile wurden ausgelassen.")
        case .joinedLines: tr("Name and value were on two lines. Do they belong together?",
                              "Name und Wert standen in zwei Zeilen. Gehören sie zusammen?")
        case .repeated: tr("This test is in the report more than once. Save only one of them.",
                           "Dieser Test steht mehrmals im Befund. Sichere nur einen davon.")
        case .otherDay: tr("Another date stands in this line. The value may be from another sample.",
                           "In dieser Zeile steht ein anderes Datum. Der Wert ist vielleicht aus einer anderen Abnahme.")
        case .notInSource: tr("This value isn't in the text of the report.", "Dieser Wert kommt im Text des Befunds nicht vor.")
        }
    }
}
