import HeraBase
@testable import HeraGuide

/// Every text of the module with its place, so one test can check them all and says where a problem is.
struct PlacedText: Sendable {
    enum Role: Sendable { case title, tip, body, long }

    var place: String
    var role: Role
    var text: LocalText
}

enum GuideTexts {
    static let all: [PlacedText] = {
        let texts = metrics + scores + pages + signs + glossary + sources
        // What people without the other app read instead has to keep the same rules.
        return texts + texts.compactMap { text in
            text.text.alone.map { PlacedText(place: text.place + " alone", role: text.role, text: LocalText($0.en, $0.de)) }
        }
    }()

    private static let signs: [PlacedText] = SignGuide.groups.flatMap { group in
        [PlacedText(place: "signs", role: .title, text: group.title)] + group.entries.flatMap {
            [PlacedText(place: "sign", role: .title, text: $0.title), PlacedText(place: "sign \($0.id)", role: .tip, text: $0.meaning)]
        }
    }

    static let symbols: [(place: String, symbol: String)] = {
        var list: [(place: String, symbol: String)] = []
        func add(_ place: String, _ tips: [GuideTip]) { for tip in tips { list.append((place, tip.symbol)) } }
        for id in MetricID.allCases { add("\(id)", MetricGuide.guide(for: id).howToImprove) }
        for guide in ScoreGuide.all { add("score \(guide.id)", guide.steps + guide.notIncluded) }
        add("reads", HealthReading.writes + HealthReading.notRead)
        add("places", DataPlaces.facts + [DataPlaces.sharedFolder] + DataPlaces.control)
        add("blood test", BloodTestGuide.before)
        add("comparison", ComparisonNote.reasons)
        add("smoking", SmokingGuide.tips)
        for group in HealthReading.groups { list.append((group.id, group.symbol)) }
        for section in (SetupGuide.devices + SetupGuide.allApps) {
            list.append((section.id, section.symbol))
            add(section.id, section.steps)
        }
        return list
    }()

    static let usedSources: [GuideSource] = {
        var list = MetricID.allCases.flatMap { MetricGuide.guide(for: $0).sources }
        list += ComparisonNote.all.flatMap(\.sources)
        list += ZoneGuide.sources + HealthReading.sources + DataPlaces.sources + BloodTestGuide.sources
        return list
    }()

    private static func tips(_ place: String, _ tips: [GuideTip], _ role: PlacedText.Role = .tip) -> [PlacedText] {
        tips.flatMap { [PlacedText(place: "\(place) tip title", role: .title, text: $0.title),
                        PlacedText(place: "\(place) tip \($0.title.en)", role: role, text: $0.text)] }
    }

    private static let metrics: [PlacedText] = MetricID.allCases.flatMap { id -> [PlacedText] in
        let guide = MetricGuide.guide(for: id)
        return [PlacedText(place: "\(id) whatItIs", role: .body, text: guide.whatItIs),
                PlacedText(place: "\(id) whyItMatters", role: .body, text: guide.whyItMatters),
                PlacedText(place: "\(id) howFast", role: .body, text: guide.howFast),
                PlacedText(place: "\(id) howHeraGetsIt", role: .long, text: guide.howHeraGetsIt),
                PlacedText(place: "\(id) goodToKnow", role: .long, text: guide.goodToKnow)] + tips("\(id)", guide.howToImprove)
    }

    private static let scores: [PlacedText] = ScoreGuide.all.flatMap { guide -> [PlacedText] in
        let place = "score \(guide.id)"
        return [PlacedText(place: "\(place) question", role: .body, text: guide.question),
                PlacedText(place: "\(place) example", role: .long, text: guide.example)]
            + tips(place, guide.steps, .body) + tips(place, guide.notIncluded, .body)
            + guide.parts.flatMap { [PlacedText(place: "\(place) part title", role: .title, text: $0.title),
                                     PlacedText(place: "\(place) part \($0.id)", role: .body, text: $0.text)] }
    } + [PlacedText(place: "honesty", role: .long, text: ScoreGuide.honesty)]

    private static let pages: [PlacedText] = {
        var list: [PlacedText] = []
        for zone in ZoneGuide.all {
            list += [PlacedText(place: "zone \(zone.number)", role: .title, text: zone.title),
                     PlacedText(place: "zone \(zone.number) feeling", role: .tip, text: zone.feeling),
                     PlacedText(place: "zone \(zone.number) goodFor", role: .tip, text: zone.goodFor)]
        }
        list += [ZoneGuide.explanation, ZoneGuide.example, ZoneGuide.weeklyMinutes].map { PlacedText(place: "zones", role: .body, text: $0) }
        for topic in StatusTopic.allCases {
            list.append(PlacedText(place: "topic \(topic)", role: .title, text: spoken { topic.title }))
            for word in topic.words {
                list += [PlacedText(place: "\(topic) word", role: .title, text: word.word),
                         PlacedText(place: "\(topic) \(word.id)", role: .tip, text: word.meaning)]
                if let range = word.range { list.append(PlacedText(place: "\(topic) \(word.id) range", role: .title, text: range)) }
            }
        }
        for note in ComparisonNote.all {
            list += [PlacedText(place: note.id, role: .long, text: note.text), PlacedText(place: note.id, role: .body, text: spoken { note.title })]
        }
        list += tips("comparison", ComparisonNote.reasons)
        list += tips("smoking", SmokingGuide.tips) + [PlacedText(place: "smoking goodToKnow", role: .body, text: SmokingGuide.goodToKnow)]
        for group in HealthReading.groups {
            list += [PlacedText(place: "reads \(group.id)", role: .title, text: group.title),
                     PlacedText(place: "reads \(group.id) why", role: .tip, text: group.why),
                     PlacedText(place: "reads \(group.id) without", role: .tip, text: group.without)]
            list += group.items.map { PlacedText(place: "reads \(group.id) item", role: .body, text: $0) }
        }
        list += tips("writes", HealthReading.writes) + tips("not read", HealthReading.notRead)
        list += tips("places", DataPlaces.facts + [DataPlaces.sharedFolder]) + tips("control", DataPlaces.control) + tips("blood test", BloodTestGuide.before)
        for part in BloodTestGuide.parts {
            list += [PlacedText(place: "blood test", role: .title, text: part.title), PlacedText(place: "blood test \(part.title.en)", role: .body, text: part.text)]
        }
        for section in (SetupGuide.devices + SetupGuide.allApps) {
            list += [PlacedText(place: "setup \(section.id)", role: .title, text: section.title),
                     PlacedText(place: "setup \(section.id) gain", role: .tip, text: section.gain)] + tips("setup \(section.id)", section.steps)
        }
        list += [spoken { HealthReading.title }, spoken { HealthReading.intro }, spoken { HealthReading.beforeAsking }, spoken { HealthReading.changeLater },
                 spoken { HealthReading.deniedLooksEmpty }, spoken { HealthReading.writesNothingElse }, spoken { DataPlaces.title },
                 spoken { DataPlaces.intro }, spoken { SetupGuide.title }, spoken { SetupGuide.intro }, spoken { SetupGuide.appsNote },
                 spoken { BloodTestGuide.title }, spoken { BloodTestGuide.intro }]
            .map { PlacedText(place: "page", role: .body, text: $0) }
        list += GuideHeading.allCases.map { heading in PlacedText(place: "heading \(heading)", role: .title, text: spoken { heading.title }) }
        return list
    }()

    private static let glossary: [PlacedText] = GlossaryEntry.all.flatMap {
        [PlacedText(place: "glossary \($0.id)", role: .title, text: $0.term), PlacedText(place: "glossary \($0.id)", role: .tip, text: $0.text)]
    }

    private static let sources: [PlacedText] = Set(usedSources).map { PlacedText(place: "source \($0.address)", role: .body, text: $0.title) }

    /// Reads a text that follows the current language in both.
    private static func spoken(_ text: () -> String) -> LocalText {
        LocalText(HeraLanguage.$forced.withValue(false, operation: text), HeraLanguage.$forced.withValue(true, operation: text))
    }
}
