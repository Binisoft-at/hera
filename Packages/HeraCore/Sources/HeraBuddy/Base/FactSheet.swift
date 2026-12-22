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

    /// The facts an answer talks about, for the chips under it: their value or their name is in the text.
    public static func mentioned(in answer: String, facts: [BuddyFact], maxCount: Int = 6) -> [BuddyFact] {
        Array(facts.filter { fact in
            guard !fact.isMissing else { return false }
            let value = fact.valueText
            return value.contains(where: \.isNumber) && answer.contains(value)
                || answer.range(of: fact.label.text, options: .caseInsensitive) != nil
        }.prefix(maxCount))
    }

    public static func text(_ facts: [BuddyFact], characters: Int = characterLimit) -> String {
        fitting(facts, characters: characters).map(line).joined(separator: "\n")
    }
}
