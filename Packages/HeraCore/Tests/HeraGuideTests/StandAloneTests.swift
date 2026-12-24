import Foundation
import HeraBase
@testable import HeraGuide
import Testing

@Suite("The guide for someone who only has Hera")
struct StandAloneTests {
    private static let names = try! NSRegularExpression(pattern: #"\b(George|Nina|Serena|Maria|Theo|Finn|Thalia|Binisoft)\b"#)

    private func namesApp(_ text: String) -> Bool { Self.names.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }

    /// Everything that is shown to someone without our other apps.
    private static var texts: [(place: String, text: String)] {
        var list: [(place: String, text: String)] = []
        func add(_ place: String, _ texts: LocalText...) { list += texts.map { (place: place, text: $0.text) } }
        func addTips(_ place: String, _ tips: [GuideTip]) { for tip in tips { add(place, tip.title, tip.text) } }
        for metric in MetricID.allCases where metric.isOffered(hasData: false) {
            let guide = MetricGuide.guide(for: metric)
            add("\(metric)", guide.whatItIs, guide.whyItMatters, guide.howFast, guide.howHeraGetsIt, guide.goodToKnow)
            addTips("\(metric)", guide.howToImprove)
        }
        for guide in ScoreGuide.all {
            add("score \(guide.id)", guide.question, guide.example)
            addTips("score \(guide.id)", guide.steps + guide.notIncluded)
            for part in guide.parts.shown { add("score \(guide.id)", part.title, part.text) }
        }
        for topic in StatusTopic.allCases { for word in topic.words { add("\(topic)", word.word, word.meaning) } }
        for entry in GlossaryEntry.sorted { add("word \(entry.id)", entry.term, entry.text) }
        for section in SetupGuide.sections {
            add("setup \(section.id)", section.title, section.gain)
            addTips("setup \(section.id)", section.steps)
        }
        for group in HealthReading.groups { for text in [group.title, group.why, group.without] + group.items { add("reads \(group.id)", text) } }
        for entry in SignGuide.groups.flatMap(\.entries) { add("sign", entry.title, entry.meaning) }
        for note in ComparisonNote.all { add("comparison", note.text) }
        addTips("smoking", SmokingGuide.tips)
        addTips("comparison", ComparisonNote.reasons)
        addTips("writes", HealthReading.writes + HealthReading.notRead)
        addTips("blood test", BloodTestGuide.before)
        for part in BloodTestGuide.parts { add("blood test", part.title, part.text) }
        list += [SetupGuide.intro, HealthReading.intro, HealthReading.beforeAsking, HealthReading.changeLater, HealthReading.deniedLooksEmpty].map { (place: "page", text: $0) }
        return list
    }

    @Test("No text names an app the person doesn't have", arguments: [false, true])
    func alone(isGerman: Bool) {
        HeraLanguage.$forced.withValue(isGerman) {
            SiblingApps.$forced.withValue([]) {
                let texts = Self.texts
                #expect(texts.count > 700)
                for (place, text) in texts { #expect(!namesApp(text), "\(place): \(text)") }
            }
        }
    }

    @Test("With all apps their names are there")
    func together() {
        SiblingApps.$forced.withValue(Set(SiblingApp.allCases)) {
            #expect(Self.texts.count { namesApp($0.text) } > 40)
            #expect(StatusTopic.shown == StatusTopic.allCases)
            #expect(GlossaryEntry.sorted.contains { $0.id == "powerHour" } && GuideSearch.hits(for: "Power hour").first?.target == .glossary("powerHour"))
        }
        SiblingApps.$forced.withValue([]) {
            #expect(!GlossaryEntry.sorted.contains { $0.id == "powerHour" } && !GuideSearch.hits(for: "Power hour").contains { $0.target == .glossary("powerHour") })
            #expect(!GuideSearch.hits(for: "Hard sets").contains { $0.target == .metric(.hardSets) })
            // Both need sets, and only George has them.
            #expect(!StatusTopic.shown.contains(.weeklySets) && !StatusTopic.shown.contains(.muscleFreshness) && StatusTopic.shown.contains(.trainingLoad))
        }
    }

    @Test("Every sign of the app is explained")
    func signs() {
        let explained = Set(SignGuide.groups.flatMap(\.entries).flatMap(\.marks))
        for sign in StatSign.all { #expect(explained.contains(sign.mark), "\(sign.word.en)") }
        let titles = SignGuide.groups.flatMap(\.entries).map(\.id)
        #expect(Set(titles).count == titles.count)
    }

    @Test("The number to call fits the country")
    func numbers() {
        func texts() -> String {
            ([MetricGuide.guide(for: .systolic).goodToKnow] + MetricGuide.guide(for: .bodyTemperature).howToImprove.map(\.text) + SmokingGuide.tips.map(\.text))
                .map { $0.en + $0.de }.joined(separator: " ")
        }
        HeraRegion.$forced.withValue("AT") { #expect(["ruf 144.", "In Österreich erreichst du 1450 rund um die Uhr.", "0800 810 013"].allSatisfy(texts().contains)) }
        HeraRegion.$forced.withValue("US") {
            let texts = texts()
            #expect(texts.contains("call 911.") && texts.contains("1-800-784-8669") && !["112", "144", "142", "1450"].contains(where: texts.contains))
        }
        HeraRegion.$forced.withValue("ZZ") {
            let texts = texts()
            #expect(texts.contains("your local emergency number") && texts.contains("Rauchstopp-Beratung") && !["112", "144", "1450", "0800"].contains(where: texts.contains))
        }
    }
}
