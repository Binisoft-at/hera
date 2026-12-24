import Foundation

public extension HeraFormat {
    /// Turns the short signs of a text back into words, for VoiceOver: "Ø 8,420 · 7 d" becomes "average 8,420 · 7 days".
    /// Not for blood pressure: "120/80" would become "120 of 80".
    static func spoken(_ short: String) -> String {
        switch short {
        case "–": return tr("no value", "kein Wert")
        case "…": return tr("still calculating", "wird noch berechnet")
        default: return (HeraLanguage.isGerman ? SpokenRule.german : SpokenRule.english).reduce(short) { $1.apply(to: $0) }
        }
    }
}

/// One sign and its word. The order of the rules matters: "min" has to be gone before the lengths of time are read.
private struct SpokenRule: @unchecked Sendable {
    // Matching is safe from several threads, the class only isn't marked for it on every platform.
    private let expression: NSRegularExpression
    private let words: String

    private init(_ pattern: String, _ words: String) {
        expression = try! NSRegularExpression(pattern: pattern)
        self.words = words
    }

    func apply(to text: String) -> String {
        expression.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: words)
    }

    static let english = rules(isGerman: false), german = rules(isGerman: true)

    private static func rules(isGerman: Bool) -> [SpokenRule] {
        func rule(_ pattern: String, _ en: String, _ de: String) -> SpokenRule { SpokenRule(pattern, isGerman ? de : en) }
        let day = isGerman ? "T" : "d"
        return [
            rule(#"Ø\s*"#, "average ", "Durchschnitt "),
            rule(#"(?<![\p{L}\d])max\s+(?=[\d≈−])"#, "highest ", "Höchstwert "),
            // Not the minutes of "45 min 30".
            rule(#"(?<![\p{L}\d]|\d\s)min\s+(?=[\d≈−])"#, "lowest ", "Tiefstwert "),
            rule(#"≈\s*"#, "about ", "ungefähr "),
            rule(#"±\s*"#, "plus or minus ", "plus minus "),
            rule(#"≥\s*"#, "at least ", "mindestens "),
            rule(#"≤\s*"#, "at most ", "höchstens "),
            rule(#"<\s*(?=\d)"#, "below ", "unter "),
            rule(#">\s*(?=\d)"#, "above ", "über "),
            rule(#"(?<=[\p{L}\d%.])\s*–\s*(?=[−+]?\d)"#, " to ", " bis "),
            rule(#"\s*/\s*(?=(Tag|day)\b)"#, " a ", " am "),
            rule(#"\s*/\s*(?=(Nacht|Woche|night|week)\b)"#, " a ", " pro "),
            rule(#"(?<=\d)\s?/\s?(?=\d)"#, " of ", " von "),
            rule(#"(?<=[\p{L}%])\s/\s(?=\d)"#, " of ", " von "),
            rule(#"(?<![\d.,])1\s?×"#, "once", "einmal"),
            rule(#"(\d)\s?×"#, "$1 times", "$1-mal"),
            rule(#"\s*✓"#, " done", " erledigt"),
            rule(#"(?<![\d.,])1\s\#(day)\b"#, "1 day", "1 Tag"),
            rule(#"(?<=\d)\s\#(day)\b"#, " days", " Tage"),
            rule(#"(?<![\d.,])1h\b"#, "1 hour", "1 Stunde"),
            rule(#"(?<=\d)h\b"#, " hours", " Stunden"),
            rule(#"(?<![\d.,])1m\b"#, "1 minute", "1 Minute"),
            rule(#"(?<=\d)m\b"#, " minutes", " Minuten"),
        ]
    }
}
