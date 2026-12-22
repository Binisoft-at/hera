import Foundation
import HeraBase

/// The topics of the journal's list, in the order people see them.
public enum JournalGroup: String, Codable, CaseIterable, Sendable, Identifiable {
    case substances, food, diet, supplements, evening, recovery, mind, life, health, intimacy, activity, custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .substances: tr("Alcohol, caffeine and more", "Alkohol, Koffein und mehr")
        case .food: tr("Food and drink", "Essen und Trinken")
        case .diet: tr("Way of eating", "Ernährungsweise")
        case .supplements: tr("Supplements", "Nahrungsergänzung")
        case .evening: tr("Evening and bedroom", "Abend und Schlafzimmer")
        case .recovery: tr("Recovery", "Erholung")
        case .mind: tr("Mind and people", "Kopf und Menschen")
        case .life: tr("Work and travel", "Arbeit und Reisen")
        case .health: tr("Health", "Gesundheit")
        case .intimacy: tr("Intimacy and cycle", "Intimität und Zyklus")
        case .activity: tr("Movement and measured", "Bewegung und Gemessenes")
        case .custom: tr("My own", "Eigene")
        }
    }

    public var symbol: String {
        switch self {
        case .substances: "wineglass.fill"
        case .food: "fork.knife"
        case .diet: "leaf.circle.fill"
        case .supplements: "pills.fill"
        case .evening: "bed.double.fill"
        case .recovery: "sofa.fill"
        case .mind: "brain.head.profile"
        case .life: "briefcase.fill"
        case .health: "cross.case.fill"
        case .intimacy: "heart.fill"
        case .activity: "figure.walk"
        case .custom: "star.fill"
        }
    }

    /// Only shown after the person turned it on: private topics don't belong on a screen others may see.
    public var isHiddenByDefault: Bool { self == .intimacy }
}

/// The three sections of a journal day.
public enum JournalSlot: String, Codable, CaseIterable, Sendable, Identifiable {
    case daytime, nighttime, automatic

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .daytime: tr("Daytime", "Tagsüber")
        case .nighttime: tr("Nighttime", "In der Nacht")
        case .automatic: tr("Automatic", "Automatisch")
        }
    }

    public var symbol: String {
        switch self {
        case .daytime: "sun.max.fill"
        case .nighttime: "moon.stars.fill"
        case .automatic: "wand.and.stars"
        }
    }
}

/// Journal day D is the day D and the night that follows it. Everything written for D is compared with the values of D + 1:
/// one fixed step, because searching for the best delay would create false findings.
public enum JournalTiming: String, Codable, Sendable {
    /// Happened on the day before the night.
    case dayBeforeNight
    /// Belongs to the night itself, so it is only known the next morning.
    case night
}

/// The unit of an amount.
public struct JournalUnit: Codable, Hashable, Sendable {
    /// After a number: "2 drinks", "80 mg".
    public var plural: LocalText
    /// After "1", when the word changes: "1 drink".
    public var singular: LocalText?

    public init(_ plural: LocalText, singular: LocalText? = nil) {
        self.plural = plural
        self.singular = singular
    }

    public func text(_ value: Double) -> String {
        let decimals = value == value.rounded() ? 0 : 1
        let word = (value == 1 ? singular ?? plural : plural).text
        let space = word == "%" && !HeraLanguage.isGerman || word.isEmpty ? "" : "\u{00A0}"
        return HeraFormat.number(value, decimals: decimals) + space + word
    }

    /// "per drink", "per 100 mg": the step an effect is given for.
    func perText(_ step: Double) -> String {
        if step == 1, let singular { return tr("per ", "pro ") + singular.text }
        return tr("per ", "pro ") + text(step)
    }
}

/// How a factor is answered.
public enum JournalAnswerType: Codable, Hashable, Sendable {
    case yesNo
    /// A number. `step` moves the stepper, `start` is the first value it offers, `effectStep` is the amount an insight talks
    /// about ("per 100 mg").
    case amount(unit: JournalUnit, step: Double, start: Double, maximum: Double, effectStep: Double)
    /// Whole steps, for example 1…5 or 0…3.
    case scale(low: Int, high: Int)
    /// A clock time, or "no" when it didn't happen that day.
    case time

    public static let fiveSteps = JournalAnswerType.scale(low: 1, high: 5)

    public var isYesNo: Bool { self == .yesNo }

    /// Zero means "didn't happen", so days can be split into with and without.
    var hasZero: Bool {
        switch self {
        case .yesNo, .amount: true
        case .scale(let low, _): low == 0
        case .time: false
        }
    }

    /// The change in the number an effect is reported for. A later hour is the smallest step that means something for a time.
    var effectStep: Double {
        switch self {
        case .yesNo, .scale: 1
        case .amount(_, _, _, _, let effectStep): effectStep > 0 && effectStep.isFinite ? effectStep : 1
        case .time: 60
        }
    }

    /// "per drink", "per step", "per hour later". nil for yes/no.
    public var effectStepText: String? {
        switch self {
        case .yesNo: nil
        case .amount(let unit, _, _, _, let effectStep): unit.perText(effectStep)
        case .scale: tr("per step on the scale", "pro Stufe")
        case .time: tr("per hour later", "pro Stunde später")
        }
    }
}

/// What turns a measured value into "yes".
public struct JournalTarget: Codable, Hashable, Sendable {
    public enum Rule: String, Codable, Sendable { case atLeast, above, below }

    public var rule: Rule
    /// nil when the limit is personal and comes with the day's facts (strain target, protein goal).
    public var value: Double?
    public var unit: JournalUnit

    public init(_ rule: Rule, _ value: Double?, unit: JournalUnit) {
        self.rule = rule
        self.value = value
        self.unit = unit
    }

    func isMet(_ measured: Double, threshold: Double) -> Bool {
        switch rule {
        case .atLeast: measured >= threshold
        case .above: measured > threshold
        case .below: measured < threshold
        }
    }
}

/// One thing the journal asks or measures. Factors of the person or of a program have the id "custom.<slug>".
public struct JournalFactor: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: LocalText
    /// A short second line, for example "Less than 3 hours before bed".
    public var note: LocalText?
    /// SF Symbol.
    public var symbol: String
    public var group: JournalGroup
    public var slot: JournalSlot
    public var timing: JournalTiming
    public var answer: JournalAnswerType
    /// Part of the short list a new journal starts with.
    public var isOnByDefault: Bool
    /// The limit of an automatic yes/no factor.
    public var target: JournalTarget?
    /// Numbers this factor must not be compared with, because it is part of them or the same thing in other words.
    public var excludedOutcomes: [MetricID]
    /// The factor is movement itself, so strain must not be held constant when it is tested.
    public var isMovement: Bool
    /// Adds "Don't change medication based on this."
    public var isMedicine: Bool

    public init(id: String, title: LocalText, note: LocalText? = nil, symbol: String = "star.fill", group: JournalGroup = .custom,
                slot: JournalSlot = .daytime, timing: JournalTiming? = nil, answer: JournalAnswerType = .yesNo,
                isOnByDefault: Bool = false, target: JournalTarget? = nil, excludedOutcomes: [MetricID] = [],
                isMovement: Bool = false, isMedicine: Bool = false) {
        self.id = id
        self.title = title
        self.note = note
        self.symbol = symbol
        self.group = group
        self.slot = slot
        self.timing = timing ?? (slot == .nighttime ? .night : .dayBeforeNight)
        self.answer = answer
        self.isOnByDefault = isOnByDefault
        self.target = target
        self.excludedOutcomes = excludedOutcomes
        self.isMovement = isMovement
        self.isMedicine = isMedicine
    }

    public var isAutomatic: Bool { slot == .automatic }
    public var isCustom: Bool { id.hasPrefix(Self.customPrefix) }

    static let customPrefix = "custom."

    /// A factor with the person's own words. `existing` keeps ids apart when two names give the same slug.
    public static func custom(_ name: String, answer: JournalAnswerType = .yesNo, slot: JournalSlot = .daytime,
                              symbol: String = "star.fill", existing: Set<String> = []) -> JournalFactor {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = customPrefix + slug(name)
        var id = base, number = 2
        while existing.contains(id) {
            id = "\(base)-\(number)"
            number += 1
        }
        return JournalFactor(id: id, title: LocalText(name, name), symbol: symbol, slot: slot, answer: answer)
    }

    /// "Grüner Tee!" → "gruener-tee". The same on every device and in every language setting.
    public static func slug(_ name: String) -> String {
        let special: [Character: String] = ["ä": "ae", "ö": "oe", "ü": "ue", "ß": "ss", "æ": "ae", "ø": "oe"]
        let plain = name.precomposedStringWithCanonicalMapping.lowercased()
            .reduce(into: "") { $0 += special[$1] ?? String($1) }
            .decomposedStringWithCanonicalMapping
        var result = ""
        for scalar in plain.unicodeScalars {
            switch scalar {
            case "a"..."z", "0"..."9": result.unicodeScalars.append(scalar)
            case _ where scalar.properties.generalCategory == .nonspacingMark: continue
            default: if !result.isEmpty, !result.hasSuffix("-") { result += "-" }
            }
        }
        let trimmed = String(result.prefix(40)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "factor" : trimmed
    }

    /// The title inside an English sentence ("without alcohol"); German nouns keep their capital letter.
    var titleInSentence: String {
        let text = title.text
        guard !HeraLanguage.isGerman, !isCustom, let first = text.first, first.isUppercase,
              text.dropFirst().first?.isLowercase == true else { return text }
        return first.lowercased() + text.dropFirst()
    }
}
