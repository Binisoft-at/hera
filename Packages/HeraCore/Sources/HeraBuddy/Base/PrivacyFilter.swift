import Foundation
import HeraBase

/// Takes out what never belongs in a request, whatever the person typed.
public enum PrivacyFilter {
    public static let mark = "[removed]"

    /// Removes e-mail addresses, keys, phone numbers, IBANs, Austrian insurance numbers, and the given names.
    public static func scrub(_ text: String, names: [String] = []) -> String {
        var result = text
        for regex in patterns {
            result = regex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: (result as NSString).length), withTemplate: mark)
        }
        // Longest first, so "Anna Maria" goes before "Anna". One letter is no name.
        for name in names.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).filter({ $0.count > 1 }).sorted(by: { $0.count > $1.count }) {
            let pattern = #"(?<!\w)"# + NSRegularExpression.escapedPattern(for: name) + #"(?!\w)"#
            result = result.replacingOccurrences(of: pattern, with: mark, options: [.regularExpression, .caseInsensitive])
        }
        return result
    }

    private static let patterns: [NSRegularExpression] = [
        #"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#,
        #"\bsk-[A-Z0-9_-]{8,}"#,
        #"\b[A-Z]{2}\d{2}(?:\s?[A-Z0-9]{4}){3,7}(?:\s?[A-Z0-9]{1,4})?\b"#,
        // Austrian social insurance number: four digits and a birth date.
        #"(?<!\d)\d{4}[ ]?(?:0[1-9]|[12]\d|3[01])(?:0[1-9]|1[0-5])\d{2}(?!\d)"#,
        #"(?<![\d.,])(?:\+|00)\d{1,3}[\s/()-]{0,2}\d(?:[\s/()-]?\d){6,12}(?!\d)"#,
        #"(?<![\d.,])0\d{2,4}[\s/-]?\d{3}(?:[\s/-]?\d){2,7}(?![\d.,])"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
}

/// What a question would take along, in plain words. Built from the same facts as the request itself.
public struct SentReport: Equatable, Sendable {
    public struct Item: Equatable, Identifiable, Sendable {
        /// The fact's id.
        public var id: String
        public var title: String
        public var value: String
        public var isHealthData: Bool
    }

    public let question: String
    public let items: [Item]
    /// How many facts stay here because health values are hidden.
    public let heldBack: Int
    /// The model has tools that read more values.
    public let mayAskForMore: Bool
    /// Sentences for the "What is sent" sheet, written together with the items so that both are in one language.
    public let lines: [String]

    /// - Parameters:
    ///   - facts: exactly the facts that are sent.
    ///   - heldBack: how many health facts were taken out before.
    ///   - continuesChat: earlier questions and answers of the same conversation go along.
    public init(question: String, facts: [BuddyFact], heldBack: Int = 0, names: [String] = [], mayAskForMore: Bool = false, continuesChat: Bool = false) {
        let question = PrivacyFilter.scrub(question, names: names)
        let items = facts.map { fact in
            let value = fact.comparisonText.map { "\(fact.valueText) (\($0))" } ?? fact.valueText
            return Item(id: fact.id, title: PrivacyFilter.scrub(fact.label.text, names: names),
                        value: PrivacyFilter.scrub(value, names: names), isHealthData: fact.isHealthData)
        }
        self.question = question
        self.items = items
        self.heldBack = heldBack
        self.mayAskForMore = mayAskForMore
        var lines = [question.isEmpty ? tr("Your question, as you type it.", "Deine Frage, so wie du sie schreibst.")
                         : tr("Your question: “\(question)”", "Deine Frage: „\(question)“")]
        lines += items.map { "\($0.title): \($0.value)" }
        if items.isEmpty { lines.append(tr("No values.", "Keine Werte.")) }
        if heldBack > 0 {
            lines.append(heldBack == 1 ? tr("1 health value stays on this device.", "1 Gesundheitswert bleibt auf diesem Gerät.")
                             : tr("\(heldBack) health values stay on this device.", "\(heldBack) Gesundheitswerte bleiben auf diesem Gerät."))
        }
        if continuesChat { lines.append(tr("Your chat with Claude so far.", "Dein bisheriger Chat mit Claude.")) }
        if mayAskForMore {
            lines.append(tr("The model may ask for more, such as a month of one value. Hera then sends that too.",
                            "Das Modell kann nach mehr fragen, etwa nach einem Monat eines Werts. Hera sendet dann auch das."))
        }
        // "Adds", because a birth date that somebody types is part of the question.
        lines.append(tr("Hera never adds your name, e-mail, birth date, location or devices.",
                        "Name, E-Mail, Geburtsdatum, Standort und Geräte fügt Hera nie hinzu."))
        self.lines = lines
    }
}
