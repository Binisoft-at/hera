import Foundation
import HeraBase

/// Facts as compact text for a model. The words come from the current language, so the model can copy them.
public enum FactSheet {
    /// About 900 tokens, the share of a small model's memory planned for facts.
    public static let characterLimit = 2_700

    /// "recovery: Recovery = 74% (usually 60%, range 58–79%), +8 points".
    public static func line(_ fact: BuddyFact) -> String {
        var text = "\(fact.id): \(fact.label.text) = \(fact.valueText)"
        if let notes = fact.comparisonText { text += " (\(notes))" }
        if let effect = fact.effect { text += ", \(HeraFormat.signed(effect)) \(tr("points", "Punkte"))" }
        // One fact is one line, also when a title holds a line break.
        return text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    /// The most important facts that fit, in their original order.
    public static func fitting(_ facts: [BuddyFact], characters: Int = characterLimit) -> [BuddyFact] {
        var room = characters
        var kept = Set<Int>()
        let order = facts.indices.sorted { (facts[$1].importance, $0) < (facts[$0].importance, $1) }
        for index in order {
            let length = line(facts[index]).count + 1
            guard length <= room else { continue }
            room -= length
            kept.insert(index)
        }
        return facts.indices.filter(kept.contains).map { facts[$0] }
    }

    /// The facts an answer talks about, for the chips under it: their name is in the text, or a value that nothing named there has.
    /// The same name with the same value comes only once, also when a score and one of its parts both carry it.
    public static func mentioned(in answer: String, facts: [BuddyFact], maxCount: Int = 6) -> [BuddyFact] {
        let known = facts.filter { !$0.isMissing }
        // The longest name first and then taken out, so "HRV asleep" doesn't also find "Asleep".
        var rest = answer, named = Set<String>()
        for name in Set(known.map(\.label.text)).sorted(by: { ($1.count, $0) < ($0.count, $1) }) where !name.isEmpty {
            while let range = rest.range(of: word(name), options: [.regularExpression, .caseInsensitive]) {
                named.insert(name)
                rest.replaceSubrange(range, with: "|")
            }
        }
        let explained = Set(known.filter { named.contains($0.label.text) }.map(\.valueText))
        var seen = Set<String>()
        return Array(known.filter { fact in
            let value = fact.valueText
            // A bare "2" can mean anything. "59 ms" or "22:45" can't.
            let isTelling = value.contains(where: \.isNumber) && value.contains { !$0.isNumber }
            guard named.contains(fact.label.text)
                || isTelling && !explained.contains(value) && answer.range(of: word(value), options: .regularExpression) != nil else { return false }
            return seen.insert(fact.label.text + "|" + value).inserted
        }.prefix(maxCount))
    }

    /// The facts behind one of Hera's own answers, in the order she names them. She knows them, so nothing has to be looked for in the text.
    /// What has no number is in the sentence already.
    public static func behind(_ message: BuddyMessage, facts: [BuddyFact], maxCount: Int = 6) -> [BuddyFact] {
        var seen = Set<String>()
        return Array(message.why.compactMap { facts[id: $0] }.filter { fact in
            !fact.isMissing && fact.valueText.contains(where: \.isNumber) && seen.insert(fact.label.text + "|" + fact.valueText).inserted
        }.prefix(maxCount))
    }

    /// The text as whole words: "Strain" isn't in "Restraint".
    private static func word(_ text: String) -> String {
        "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: text) + "(?![\\p{L}\\p{N}])"
    }

    public static func text(_ facts: [BuddyFact], characters: Int = characterLimit) -> String {
        fitting(facts, characters: characters).map(line).joined(separator: "\n")
    }
}
