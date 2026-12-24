import HeraBase
import Testing
@testable import HeraGuide

// Without our other apps their numbers and words are left out, so here all of them are known.
@Suite("Search in the guide")
struct SearchTests {
    @Test("Every metric is found by its title in both languages", arguments: MetricID.allCases.filter { !MetricID.unfinished.contains($0) })
    func everyTitle(id: MetricID) {
        SiblingApps.$forced.withValue(Set(SiblingApp.allCases)) {
            for title in [id.info.title.en, id.info.title.de] {
                // Some titles are shared with a glossary entry, so the first few count.
                #expect(GuideSearch.hits(for: title).prefix(4).contains { $0.target == .metric(id) }, "\(title)")
            }
        }
    }

    @Test("Every glossary entry is found by its term")
    func everyTerm() {
        SiblingApps.$forced.withValue(Set(SiblingApp.allCases)) {
            for entry in GlossaryEntry.all {
                for term in [entry.term.en, entry.term.de] + entry.aliases {
                    #expect(GuideSearch.hits(for: term).contains { $0.target == .glossary(entry.id) }, "\(term)")
                }
            }
        }
    }

    @Test("Umlauts, capitals and small numbers don't matter", arguments: ["Schlafbedarf", "SCHLAFBEDARF", "  schlafbedarf  "])
    func spelling(query: String) {
        #expect(GuideSearch.hits(for: query).first?.title.de == "Schlafbedarf")
    }

    @Test("Different ways to type the same word")
    func variants() {
        let expected = Set(GuideSearch.hits(for: "Körperfett").map(\.id))
        #expect(!expected.isEmpty)
        #expect(Set(GuideSearch.hits(for: "Koerperfett").map(\.id)) == expected)
        #expect(Set(GuideSearch.hits(for: "korperfett").map(\.id)) == expected)
        for query in ["VO₂max", "vo2max", "vo2 max", "VO2-Max"] {
            #expect(GuideSearch.hits(for: query).contains { $0.target == .metric(.vo2Max) }, "\(query)")
        }
    }

    @Test("The exact name comes before longer ones")
    func ranking() {
        #expect(GuideSearch.hits(for: "hrv").prefix(2).map(\.target) == [.glossary("hrv"), .metric(.hrv)])
        #expect(GuideSearch.hits(for: "stress").first?.target == .metric(.stress))
        #expect(GuideSearch.hits(for: "rem").contains { $0.target == .glossary("rem") })
    }

    @Test("Other names lead to the right entry")
    func aliases() {
        #expect(GuideSearch.hits(for: "baseline").contains { $0.target == .glossary("baseline") })
        #expect(GuideSearch.hits(for: "Cholesterin").contains { $0.target == .glossary("ldl") })
        #expect(GuideSearch.hits(for: "Blutalter").contains { $0.target == .glossary("phenoAge") })
        #expect(GuideSearch.hits(for: "sleep need").contains { $0.target == .metric(.sleepNeed) })
    }

    @Test("Strange input finds nothing and doesn't crash")
    func absurd() {
        for query in ["", "   ", "\n\t", "-", "zzzzqqq", String(repeating: "zzq ", count: 20_000)] {
            #expect(GuideSearch.hits(for: query).isEmpty, "\(query.prefix(20))")
        }
        #expect(!GuideSearch.hits(for: String(repeating: "schlaf ", count: 20_000)).isEmpty)
        #expect(GuideSearch.hits(for: "sleep", limit: 0).isEmpty)
        #expect(GuideSearch.hits(for: "sleep", limit: -3).isEmpty)
        #expect(GuideSearch.hits(for: "sleep", limit: 2).count == 2)
        #expect(GuideSearch.hits(for: "👩‍⚕️\u{0301}%[({*\\").isEmpty)
    }
}
