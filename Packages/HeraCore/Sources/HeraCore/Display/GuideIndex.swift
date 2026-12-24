import Foundation
import HeraBase
import HeraGuide

/// Everything the guide can open.
public enum GuideTopic: Hashable, Sendable {
    /// One of the six scores, Biological Age or the Health Score: how it is made.
    case score(MetricID)
    case metric(MetricID)
    case group(MetricGroup)
    /// `GlossaryEntry.id`.
    case word(String)
    case zones, statusWords, signs, glossary, otherApps, sources
    /// How to get the most out of Hera, and one app or device of it (`SetupSection.id`).
    case setup, setupPart(String)
    case healthReading, dataPlaces
    case bloodTest
}

/// A line in the guide: where it leads and what it says.
public struct GuideRow: Hashable, Identifiable, Sendable {
    public var topic: GuideTopic
    public var symbol: String
    public var title: String
    public var preview: String

    public var id: GuideTopic { topic }

    public init(_ topic: GuideTopic, symbol: String, title: String, preview: String) {
        self.topic = topic
        self.symbol = symbol
        self.title = title
        self.preview = preview
    }
}

/// Found lines of one kind.
public struct GuideFinds: Hashable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case scores, basics, metrics, words

        public var title: String {
            switch self {
            case .scores: tr("Scores", "Scores")
            case .basics: tr("Good to understand", "Gut zu verstehen")
            case .metrics: tr("Metrics", "Messwerte")
            case .words: tr("Glossary", "Glossar")
            }
        }
    }

    public var kind: Kind
    public var rows: [GuideRow]
    public var id: Kind { kind }
}

/// The table of contents of "What the numbers mean", and one search over all of it.
public enum GuideIndex {
    public static var scores: [GuideRow] {
        ScoreGuide.all.filter { !MetricID.unfinished.contains($0.id) }.map { GuideRow(.score($0.id), symbol: $0.id.symbol, title: $0.id.title, preview: $0.question.text) }
    }

    public static var groups: [GuideRow] {
        MetricGroup.allCases.filter { $0 != .scores }.compactMap { group in
            let metrics = MetricCatalog.metrics(in: group).filter { $0.isOffered(hasData: false) }
            // Some groups only have numbers from our other apps.
            guard !metrics.isEmpty else { return nil }
            return GuideRow(.group(group), symbol: metrics.first?.symbol ?? "number", title: group.title, preview: metrics.prefix(3).map(\.title).joined(separator: ", "))
        }
    }

    public static var basics: [GuideRow] {
        [GuideRow(.zones, symbol: "heart.circle", title: tr("Heart rate zones", "Pulszonen"), preview: tr("Five zones, what each feels like and what it is good for.", "Fünf Zonen, wie sie sich anfühlen und wofür sie gut sind.")),
         GuideRow(.statusWords, symbol: "text.badge.checkmark", title: tr("The words next to a number", "Die Wörter neben einer Zahl"), preview: tr("“Normal”, “higher”, “early”: what they mean and where they begin.", "„Normal“, „höher“, „früh“: was sie bedeuten und wo sie beginnen.")),
         GuideRow(.signs, symbol: "textformat", title: SignGuide.title, preview: tr("Ø, min, max, ≈ and the small green line.", "Ø, min, max, ≈ und der kleine grüne Strich.")),
         GuideRow(.bloodTest, symbol: "testtube.2", title: BloodTestGuide.title, preview: tr("Ranges, fasting, and why values move.", "Bereiche, nüchtern sein, und warum Werte schwanken.")),
         GuideRow(.glossary, symbol: "character.book.closed", title: tr("Glossary", "Glossar"), preview: tr("\(GlossaryEntry.all.shown.count) words, explained in a few lines.", "\(GlossaryEntry.all.shown.count) Begriffe, in wenigen Zeilen erklärt.")),
         GuideRow(.otherApps, symbol: "arrow.left.arrow.right", title: tr("Why other apps show something else", "Warum andere Apps etwas anderes zeigen"), preview: ComparisonNote.Maker.allCases.map(\.name).joined(separator: ", "))]
    }

    public static var more: [GuideRow] {
        [GuideRow(.setup, symbol: "sparkles", title: SetupGuide.title, preview: SetupGuide.apps.isEmpty
                  ? tr("Watch and iPhone, step by step.", "Uhr und iPhone, Schritt für Schritt.")
                  : tr("Watch, iPhone and the Binisoft apps, step by step.", "Uhr, iPhone und die Binisoft-Apps, Schritt für Schritt.")),
         GuideRow(.healthReading, symbol: "heart.text.square", title: HealthReading.title, preview: tr("Every kind of data, and what is missing without it.", "Jede Art von Daten, und was ohne sie fehlt.")),
         GuideRow(.dataPlaces, symbol: "lock", title: DataPlaces.title, preview: tr("What stays on your device and what goes where.", "Was auf deinem Gerät bleibt und was wohin geht.")),
         GuideRow(.sources, symbol: "books.vertical", title: tr("Sources", "Quellen"), preview: tr("Studies and help pages behind the texts.", "Studien und Hilfeseiten hinter den Texten."))]
    }

    /// Everything that fits, best kind first. An empty query finds nothing.
    public static func finds(for query: String) -> [GuideFinds] {
        let words = GuideSearch.fold(String(query.prefix(80))).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        func fits(_ text: String) -> Bool {
            let text = GuideSearch.fold(text)
            return words.allSatisfy(text.contains)
        }
        let hits = GuideSearch.hits(for: query, limit: 60)
        let scoreIDs = Set(ScoreGuide.all.map(\.id))
        let scores = scores.filter { row in fits(names(row.topic)) || fits(row.preview) }
        let basics = (basics + more + setupParts).filter { fits(names($0.topic) + " " + $0.title + " " + $0.preview + " " + text($0.topic)) }
        let metrics = hits.compactMap { hit -> GuideRow? in
            guard case .metric(let metric) = hit.target, !scoreIDs.contains(metric), !MetricID.unfinished.contains(metric) else { return nil }
            return GuideRow(.metric(metric), symbol: metric.symbol, title: hit.title.text, preview: hit.preview.text)
        }
        let glossary = hits.compactMap { hit -> GuideRow? in
            guard case .glossary(let id) = hit.target else { return nil }
            return GuideRow(.word(id), symbol: "character.book.closed", title: hit.title.text, preview: hit.preview.text)
        }
        return [GuideFinds(kind: .scores, rows: scores), GuideFinds(kind: .metrics, rows: metrics), GuideFinds(kind: .words, rows: glossary),
                GuideFinds(kind: .basics, rows: basics)].filter { !$0.rows.isEmpty }
    }

    private static var setupParts: [GuideRow] {
        SetupGuide.sections.map { GuideRow(.setupPart($0.id), symbol: $0.symbol, title: $0.title.text, preview: $0.gain.text) }
    }

    /// Both languages, because many people know the English word of a German app.
    private static func names(_ topic: GuideTopic) -> String {
        switch topic {
        case .score(let metric), .metric(let metric): metric.info.title.en + " " + metric.info.title.de
        case .zones: "zones zonen heart rate puls zone 1 2 3 4 5"
        case .otherApps: "compare vergleich different anders"
        case .signs: "sign symbol icon abbreviation legend zeichen symbole abkürzungen legende"
        case .bloodTest: "lab blood test report range labor blut befund referenzbereich nüchtern"
        default: ""
        }
    }

    /// Longer texts behind a line that are worth searching.
    private static func text(_ topic: GuideTopic) -> String {
        switch topic {
        case .zones: ZoneGuide.all.map { $0.title.text + " " + $0.feeling.text }.joined(separator: " ")
        case .statusWords: StatusTopic.shown.flatMap { [$0.title] + $0.words.map(\.word.text) }.joined(separator: " ")
        case .signs: SignGuide.groups.flatMap(\.entries).map { $0.title.text + " " + $0.meaning.text }.joined(separator: " ")
        case .healthReading: HealthReading.groups.flatMap { [$0.title.text] + $0.items.map(\.text) }.joined(separator: " ")
        case .bloodTest: (BloodTestGuide.parts.map { $0.title.text + " " + $0.text.text } + BloodTestGuide.before.map { $0.title.text + " " + $0.text.text }).joined(separator: " ")
        case .setupPart(let id): SetupGuide.sections.first { $0.id == id }?.steps.map { $0.title.text + " " + $0.text.text }.joined(separator: " ") ?? ""
        default: ""
        }
    }

    /// Every source once, sorted in the language of the app.
    public static var sources: [GuideSource] {
        var seen: Set<String> = [], result: [GuideSource] = []
        let all = ZoneGuide.sources + MetricID.allCases.flatMap { MetricGuide.guide(for: $0).sources } + ComparisonNote.all.flatMap(\.sources)
            + HealthReading.sources + DataPlaces.sources + BloodTestGuide.sources
        for source in all where seen.insert(source.address).inserted { result.append(source) }
        return result.sorted { $0.title.text.localizedCaseInsensitiveCompare($1.title.text) == .orderedAscending }
    }
}
