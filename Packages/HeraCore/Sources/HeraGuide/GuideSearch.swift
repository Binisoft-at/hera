import Foundation
import HeraBase

/// One result of the search in the guide.
public struct GuideHit: Hashable, Sendable, Identifiable {
    public enum Target: Hashable, Sendable {
        case metric(MetricID)
        /// `GlossaryEntry.id`.
        case glossary(String)
    }

    public var target: Target
    public var title: LocalText
    /// The first lines of the guide or the whole glossary text.
    public var preview: LocalText

    public var id: Target { target }
}

/// Search over the titles of all metrics and the glossary. Both languages are searched, because many people know the English
/// word of a German app and the other way round.
public enum GuideSearch {
    private struct Row: Sendable {
        let hit: GuideHit
        let names: [String]
        let text: String
    }

    /// Everything there is. What this person has no use for is left out in `hits`.
    private static let rows: [Row] = MetricID.allCases.filter { !MetricID.unfinished.contains($0) }.map { metric in
        let title = metric.info.title, guide = MetricGuide.guide(for: metric)
        return Row(hit: GuideHit(target: .metric(metric), title: title, preview: guide.whatItIs),
                   names: [fold(title.en), fold(title.de)], text: "")
    } + GlossaryEntry.all.map { entry in
        Row(hit: GuideHit(target: .glossary(entry.id), title: entry.term, preview: entry.text),
            names: [fold(entry.term.en), fold(entry.term.de)] + entry.aliases.map(fold),
            text: fold(entry.text.en + " " + entry.text.de))
    }

    /// Best matches first: the exact name, then its beginning, then the beginning of a word, then anywhere, then the text of
    /// the glossary. Every word of the query has to match. An empty query finds nothing.
    public static func hits(for query: String, limit: Int = 30) -> [GuideHit] {
        // No name is longer than this, and pasted pages of text shouldn't make the field stutter.
        let words = fold(String(query.prefix(80))).split(whereSeparator: { $0 == " " }).map(String.init)
        guard !words.isEmpty, limit > 0 else { return [] }
        let phrase = words.joined(separator: " ")
        let ranked = rows.enumerated().compactMap { index, row in
            isOffered(row.hit.target) ? rank(row, phrase, words).map { (rank: $0, index: index, hit: row.hit) } : nil
        }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.prefix(limit).map(\.hit)
    }

    private static func isOffered(_ target: GuideHit.Target) -> Bool {
        switch target {
        case .metric(let metric): metric.isOffered(hasData: false)
        case .glossary(let id): GlossaryEntry.entry(id)?.app.map(SiblingApps.knows) ?? true
        }
    }

    private static func rank(_ row: Row, _ phrase: String, _ words: [String]) -> Int? {
        if row.names.contains(phrase) { return 0 }
        if row.names.contains(where: { $0.hasPrefix(phrase) }) { return 1 }
        if row.names.contains(where: { (" " + $0).contains(" " + phrase) }) { return 2 }
        if row.names.contains(where: { name in words.allSatisfy(name.contains) }) { return 3 }
        // Two letters are in almost every text.
        return phrase.count > 2 && words.allSatisfy(row.text.contains) ? 4 : nil
    }

    /// "Körperfett" is found with "korperfett" and "koerperfett", "VO₂max" with "vo2 max".
    public static func fold(_ text: String) -> String {
        var result = text.lowercased()
        for (from, to) in [("ä", "a"), ("ö", "o"), ("ü", "u"), ("ae", "a"), ("oe", "o"), ("ue", "u"), ("ß", "ss"), ("₂", "2"),
                           ("vo2 max", "vo2max"), ("-", " "), ("\u{00A0}", " ")] {
            result = result.replacingOccurrences(of: from, with: to)
        }
        return result
    }
}
