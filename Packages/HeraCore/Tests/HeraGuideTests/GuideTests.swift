import Foundation
import HeraBase
import Testing
@testable import HeraGuide

@Suite("Guide content")
struct GuideTests {
    @Test("Every metric has its own guide", arguments: MetricID.allCases)
    func everyMetric(id: MetricID) {
        let guide = MetricGuide.guide(for: id)
        #expect(guide.id == id)
        #expect((3...4).contains(guide.howToImprove.count))
        #expect(Set(guide.howToImprove.map(\.id)).count == guide.howToImprove.count)
        #expect(Set(guide.sources.map(\.id)).count == guide.sources.count)
    }

    @Test("No two metrics share a text by accident")
    func ownTexts() {
        let guides = MetricID.allCases.map { MetricGuide.guide(for: $0) }
        #expect(Set(guides.map(\.whatItIs)).count == guides.count)
        #expect(Set(guides.map(\.whyItMatters)).count == guides.count)
    }

    @Test("Symbols look like system symbol names")
    func symbols() {
        for (place, symbol) in GuideTexts.symbols {
            #expect(symbol.range(of: #"^[a-z0-9]+(\.[a-z0-9]+)*$"#, options: .regularExpression) != nil, "\(place): \(symbol)")
        }
    }

    @Test("Source addresses open")
    func addresses() {
        #expect(!GuideTexts.usedSources.isEmpty)
        for source in GuideTexts.usedSources {
            #expect(source.url?.scheme == "https", "\(source.address)")
            #expect(source.url?.host?.contains(".") == true, "\(source.address)")
            #expect(!source.address.contains(" "), "\(source.address)")
        }
    }

    /// They stand on pages called "Seele" and "Körper", where "Er" would be somebody else.
    @Test("The texts about the Health Score and its pillars name what they talk about")
    func pronouns() {
        for guide in [MetricID.healthScore, .bodyScore, .mindScore, .soulScore].map(MetricGuide.guide) {
            for text in [guide.whatItIs, guide.whyItMatters, guide.howFast, guide.howHeraGetsIt, guide.goodToKnow] {
                #expect(!["Er ", "Sie "].contains(where: text.de.hasPrefix), "\(text.de)")
            }
        }
    }

    // MARK: Scores

    @Test("Each score explains itself")
    func scores() {
        #expect(ScoreGuide.all.map(\.id) == ScoreKind.allCases.map(\.metric) + [.biologicalAge, .healthScore])
        for guide in ScoreGuide.all {
            #expect(guide.steps.count >= 3, "\(guide.id)")
            #expect(!guide.parts.isEmpty, "\(guide.id)")
            #expect(!guide.notIncluded.isEmpty, "\(guide.id)")
            #expect(Set(guide.parts.map(\.id)).count == guide.parts.count, "\(guide.id)")
            #expect(guide.version.range(of: #"\.v[0-9]+$"#, options: .regularExpression) != nil, "\(guide.id)")
            #expect(ScoreGuide.guide(for: guide.id) == guide)
        }
        #expect(ScoreGuide.guide(for: .steps) == nil)
    }

    @Test("Weights add up to 100", arguments: [ScoreKind.recovery, .sleep, .stress, .nutrition])
    func weights(kind: ScoreKind) {
        #expect(ScoreGuide.guide(for: kind).parts.compactMap(\.weight).reduce(0, +) == 100)
    }

    @Test("The Sleep score is the one Serena shows")
    func sleepWeights() {
        #expect(ScoreGuide.sleep.parts.map(\.weight) == [40, 20, 10, 25, 5])
        #expect(ScoreGuide.sleep.parts.map(\.id) == ["duration", "continuity", "timing", "depth", "latency"])
    }

    // MARK: Zones and words

    @Test("Zones follow each other without gaps")
    func zones() {
        let zones = ZoneGuide.all
        #expect(zones.map(\.number) == Array(0...5))
        #expect(zones.first?.lower == 0 && zones.last?.upper == 1)
        for (zone, next) in zip(zones, zones.dropFirst()) { #expect(zone.upper == next.lower) }
        #expect(zones[2].rangeText == "40–60%")
        HeraLanguage.$forced.withValue(true) {
            #expect(zones[2].rangeText == "40–60\u{00A0}%")
            #expect(zones[0].rangeText == "<\u{00A0}30\u{00A0}%")
            #expect(zones[5].rangeText == "≥\u{00A0}90\u{00A0}%")
        }
    }

    @Test("The example of the zones is calculated correctly")
    func zoneExample() {
        // Resting 55, maximum 185: 55 + share × 130.
        #expect((55 + ZoneGuide.all[2].lower * 130).rounded() == 107)
        #expect((55 + ZoneGuide.all[3].lower * 130).rounded() == 133)
        #expect((55 + ZoneGuide.all[4].lower * 130).rounded() == 159)
    }

    @Test("Status words are unique within a topic", arguments: StatusTopic.allCases)
    func statusWords(topic: StatusTopic) {
        #expect(topic.words.count >= 3)
        #expect(Set(topic.words.map(\.word.en)).count == topic.words.count)
        #expect(Set(topic.words.map(\.word.de)).count == topic.words.count)
    }

    @Test("Scores lead to their words")
    func topics() {
        for kind in ScoreKind.allCases { #expect(StatusTopic.topic(for: kind.metric)?.rawValue == kind.rawValue) }
        #expect(StatusTopic.topic(for: .hrv) == .usualRange)
        #expect(StatusTopic.topic(for: .steps) == nil)
    }

    @Test("The confidence words are the ones of the scores")
    func confidence() {
        for german in [false, true] {
            HeraLanguage.$forced.withValue(german) {
                #expect(Set(StatusTopic.confidence.words.map(\.word.text)) == Set(Confidence.allCases.map(\.title)))
            }
        }
    }

    // MARK: Pages

    @Test("Comparison notes are complete and unique")
    func comparisons() {
        #expect(Set(ComparisonNote.all.map(\.id)).count == ComparisonNote.all.count)
        for maker in ComparisonNote.Maker.allCases { #expect(ComparisonNote.all.contains { $0.maker == maker }, "\(maker)") }
        for note in ComparisonNote.all { #expect(!note.sources.isEmpty, "\(note.id)") }
        for metric in [MetricID.strain, .recovery, .sleepScore] { #expect(ComparisonNote.notes(for: metric).count >= 3, "\(metric)") }
        #expect(ComparisonNote.notes(for: .steps).isEmpty)
    }

    @Test("Pages have unique rows")
    func pages() {
        #expect(Set(HealthReading.groups.map(\.id)).count == HealthReading.groups.count)
        #expect(HealthReading.groups.allSatisfy { !$0.items.isEmpty })
        #expect(Set(DataPlaces.facts.map(\.id)).count == DataPlaces.facts.count)
        #expect(Set(SetupGuide.sections.map(\.id)).count == SetupGuide.sections.count)
        #expect(SetupGuide.allApps.map(\.id) == ["george", "serena", "nina", "maria", "theo", "finn", "thalia"])
        #expect((SetupGuide.devices + SetupGuide.allApps).allSatisfy { !$0.steps.isEmpty })
    }

    @Test("The glossary is unique and sorted in the language it is read in")
    func glossary() {
        #expect(Set(GlossaryEntry.all.map(\.id)).count == GlossaryEntry.all.count)
        #expect(Set(GlossaryEntry.all.map(\.term.en)).count == GlossaryEntry.all.count)
        #expect(Set(GlossaryEntry.all.map(\.term.de)).count == GlossaryEntry.all.count)
        #expect(GlossaryEntry.entry("hrv")?.term.en == "HRV")
        #expect(GlossaryEntry.entry("nothing") == nil)
        #expect(GlossaryEntry.sorted.first?.term.en == "Activation")
        HeraLanguage.$forced.withValue(true) {
            let terms = GlossaryEntry.sorted.map(\.term.de)
            // "Ü" belongs to U, not behind Z.
            #expect(terms.last?.hasPrefix("Z") == true || terms.last?.hasPrefix("W") == true)
            #expect(terms.count == GlossaryEntry.all.shown.count)
        }
    }
}
