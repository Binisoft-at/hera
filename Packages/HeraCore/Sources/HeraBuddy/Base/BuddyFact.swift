import Foundation
import HeraBase

/// How a fact's number becomes text.
public enum FactFormat: Codable, Equatable, Sendable {
    /// Decimals, unit and style of a metric.
    case metric(MetricID)
    case number(decimals: Int, unit: LocalText)
    /// Always shows its sign.
    case signed(decimals: Int, unit: LocalText)
    /// Minutes, shown as "7h 32m".
    case duration
    /// Minutes after midnight.
    case clock
    /// Only words, such as a plan item or a status. `number` is then for sorting and never shown.
    case words(LocalText)
    /// The value is not there, and why.
    case missing(NoDataReason)
    /// The value comes after more nights or days: `have` of `need`.
    case waiting(have: Int, need: Int)
}

/// Order in which facts are kept when there isn't room for all of them.
public enum FactImportance: Int, Codable, Comparable, CaseIterable, Sendable {
    case background, normal, high, critical

    public static func < (a: FactImportance, b: FactImportance) -> Bool { a.rawValue < b.rawValue }
}

/// One thing the buddy knows. Everything it says refers to facts, so every number can be traced and checked.
/// A model never sees anything else.
public struct BuddyFact: Codable, Equatable, Identifiable, Sendable {
    /// Stable code, for example "recovery" or "recovery.driver.hrv".
    public var id: String
    public var label: LocalText
    /// In the unit of `format`. nil when there is no number.
    public var number: Double?
    public var format: FactFormat
    public var day: DayKey?
    /// The detail page this fact belongs to.
    public var metric: MetricID?
    public var importance: FactImportance
    /// Taken out when the owner doesn't want health values to leave the device.
    public var isHealthData: Bool
    /// The person's own usual value, same unit.
    public var typical: Double?
    /// The person's own usual range, or a target range, same unit.
    public var low: Double?
    public var high: Double?
    /// Points added to or taken from a score.
    public var effect: Double?

    public init(id: String, label: LocalText, number: Double? = nil, format: FactFormat, day: DayKey? = nil,
                metric: MetricID? = nil, importance: FactImportance = .normal, isHealthData: Bool = true,
                typical: Double? = nil, low: Double? = nil, high: Double? = nil, effect: Double? = nil) {
        self.id = id
        self.label = label
        self.number = Self.finite(number)
        self.format = format
        self.day = day
        self.metric = metric
        self.importance = importance
        self.isHealthData = isHealthData
        self.typical = Self.finite(typical)
        self.low = Self.finite(low)
        self.high = Self.finite(high)
        self.effect = Self.finite(effect)
    }

    /// Nothing a person measures reaches a billion. Bigger numbers are broken data, and as minutes they would crash.
    private static func finite(_ value: Double?) -> Double? { value.flatMap { abs($0) < 1e9 ? $0 : nil } }

    /// True when the fact says that something is missing.
    public var isMissing: Bool {
        switch format {
        case .missing, .waiting: true
        case .words: false
        // A target such as "46–78%" is a range without a number in the middle.
        case .metric, .number, .signed, .duration, .clock: number == nil && rangeText == nil
        }
    }

    /// "74%", "7h 32m", "22:15", in the current language.
    public var valueText: String {
        switch format {
        case .words(let words): return words.text
        case .missing(let reason): return reason.text
        case .waiting(let have, let need): return tr("\(have) of \(need) so far", "bisher \(have) von \(need)")
        case .metric, .number, .signed, .duration, .clock: return number.map(text) ?? rangeText ?? "–"
        }
    }

    /// From the kept number to the one in the text; 1 except for glucose in mmol/l.
    var shownFactor: Double { if case .metric(let metric) = format { metric.shownFactor } else { 1 } }

    public var unitText: String {
        switch format {
        case .metric(let metric): metric.shownUnit
        case .number(_, let unit), .signed(_, let unit): unit.text
        case .duration, .clock, .words, .missing, .waiting: ""
        }
    }

    /// Any number of this fact (its usual value, an end of its range) in the fact's own format.
    public func text(of value: Double?) -> String {
        guard let value = Self.finite(value) else { return "–" }
        switch format {
        case .metric(let metric): return metric.text(value)
        case .number(let decimals, let unit): return Self.join(HeraFormat.number(value, decimals: decimals), unit.text)
        case .signed(let decimals, let unit): return Self.join(HeraFormat.signed(value, decimals: decimals), unit.text)
        case .duration: return HeraFormat.duration(minutes: value)
        case .clock: return ClockTime(minutes: Int(value.rounded())).text
        case .words, .missing, .waiting: return HeraFormat.number(value)
        }
    }

    /// "46–78%", in the fact's own format.
    public var rangeText: String? {
        guard let low, let high else { return nil }
        let lowText = text(of: low), highText = text(of: high)
        guard lowText != highText else { return highText }
        let unit = unitText
        guard !unit.isEmpty, lowText.hasSuffix(unit) else { return "\(lowText)–\(highText)" }
        return "\(lowText.dropLast(unit.count).trimmingCharacters(in: .whitespaces))–\(highText)"
    }

    /// "usually 60%, range 58–79%": what belongs next to the value.
    public var comparisonText: String? {
        var notes: [String] = []
        if let typical { notes.append(tr("usually ", "sonst ") + text(of: typical)) }
        if number != nil, let rangeText { notes.append(tr("range ", "Bereich ") + rangeText) }
        return notes.isEmpty ? nil : notes.joined(separator: ", ")
    }

    /// Number and unit as English writes "74%" and German "74 %".
    static func join(_ number: String, _ unit: String) -> String {
        guard !unit.isEmpty else { return number }
        return unit == "%" && !HeraLanguage.isGerman ? number + "%" : number + "\u{00A0}" + unit
    }

    var isClock: Bool {
        switch format {
        case .clock: return true
        case .metric(let metric): if case .clock = metric.info.format { return true } else { return false }
        case .number, .signed, .duration, .words, .missing, .waiting: return false
        }
    }

    var isDuration: Bool {
        switch format {
        case .duration: return true
        case .metric(let metric): if case .duration = metric.info.format { return true } else { return false }
        case .number, .signed, .clock, .words, .missing, .waiting: return false
        }
    }
}

public extension LocalText {
    /// Both languages of a text that is built with `tr`.
    static func both(_ text: () -> String) -> LocalText {
        LocalText(HeraLanguage.$forced.withValue(false, operation: text), HeraLanguage.$forced.withValue(true, operation: text))
    }
}

public extension Array where Element == BuddyFact {
    subscript(id id: String) -> BuddyFact? { first { $0.id == id } }

    /// What is left when health values must stay on the device.
    var withoutHealthData: [BuddyFact] { filter { !$0.isHealthData } }
}
