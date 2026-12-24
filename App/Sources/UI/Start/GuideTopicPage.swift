import SwiftUI
import HeraCore

/// Every page the guide can open.
struct GuideTopicPage: View {
    let topic: GuideTopic

    var body: some View {
        switch topic {
        case .score(let metric), .metric(let metric): GuideMetricPage(metric: metric)
        case .group(let group): GuideGroupPage(group: group)
        case .word(let id): GuideWordPage(id: id)
        case .zones: GuideZonesPage()
        case .statusWords: GuideStatusPage()
        case .signs: GuideSignsPage()
        case .glossary: GuideGlossaryPage()
        case .otherApps: GuideComparePage()
        case .sources: GuideSourcesPage()
        case .setup: GuideSetupPage()
        case .setupPart(let id): GuideSetupPartPage(id: id)
        case .healthReading: GuideReadingPage()
        case .dataPlaces: DataPlacesView()
        case .bloodTest: GuideBloodTestPage()
        }
    }
}

// MARK: - Metrics of one group

private struct GuideGroupPage: View {
    let group: MetricGroup
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraPage {
            GuideList(rows: MetricCatalog.metrics(in: group).filter { $0.isOffered(hasData: !app.health[$0].isEmpty) }.map { metric in
                GuideRow(.metric(metric), symbol: metric.symbol, title: metric.title, preview: MetricGuide.guide(for: metric).whatItIs.text)
            })
        }
        .navigationTitle(group.title)
        .inlineNavigationTitle()
    }
}

// MARK: - Zones

private struct GuideZonesPage: View {
    @Environment(AppModel.self) private var app

    private var anchors: HeartAnchors? { app.health.record(DayKey(Date()))?.strain.anchors }

    var body: some View {
        HeraPage(spacing: Space.section) {
            GuideText(parts: [(tr("What zones are", "Was Zonen sind"), ZoneGuide.explanation.text)])
            if let anchors { own(anchors) } else { GuideText(parts: [(tr("An example", "Ein Beispiel"), ZoneGuide.example.text)]) }
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("The zones", "Die Zonen"))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.large) {
                        ForEach(ZoneGuide.all) { zone in
                            if zone.id != ZoneGuide.all.first?.id { Hairline() }
                            row(zone)
                        }
                    }
                }
            }
            GuideText(parts: [(tr("Minutes for the week", "Minuten für die Woche"), ZoneGuide.weeklyMinutes.text)])
            GuideSourcesCard(sources: ZoneGuide.sources)
        }
        .navigationTitle(tr("Heart rate zones", "Pulszonen"))
        .inlineNavigationTitle()
    }

    private func own(_ anchors: HeartAnchors) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Your borders", "Deine Grenzen"), detail: source(anchors))
            HeraCard {
                VStack(spacing: Space.small) {
                    ValueRow(title: tr("Resting heart rate", "Ruhepuls"), value: beats(anchors.resting), symbol: "bed.double.fill", tint: ScoreKind.recovery.ink)
                    ValueRow(title: tr("Maximum heart rate", "Maximalpuls"), value: beats(anchors.maximum.bpm), symbol: "heart.fill", tint: ScoreKind.strain.ink)
                }
            }
        }
    }

    private func beats(_ value: Double) -> String { HeraFormat.number(value) + "\u{00A0}bpm" }

    private func source(_ anchors: HeartAnchors) -> String {
        switch anchors.maximum.source {
        case .age: tr("The maximum is estimated from your age. Hard workouts make it more exact.", "Der Maximalpuls ist aus dem Alter geschätzt. Harte Trainings machen ihn genauer.")
        case .observed: tr("The maximum comes from your hardest workouts.", "Der Maximalpuls kommt aus deinen härtesten Trainings.")
        case .manual: tr("You entered the maximum yourself.", "Den Maximalpuls hast du selbst eingetragen.")
        }
    }

    private func row(_ zone: ZoneGuide) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            Text(zone.number, format: .number)
                .font(.headline).monospacedDigit().foregroundStyle(Palette.text)
                .frame(minWidth: 36, minHeight: 36)
                .overlay(alignment: .leading) { Capsule().fill(color(zone)).frame(width: 4) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(zone.title.text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                ShortText(range(zone)).font(.footnote).monospacedDigit().foregroundStyle(Palette.label)
                Text(zone.feeling.text).font(.subheadline).foregroundStyle(Palette.body)
                Text(zone.goodFor.text).font(.subheadline).foregroundStyle(Palette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func color(_ zone: ZoneGuide) -> Color { Palette.zones.indices.contains(zone.number) ? Palette.zones[zone.number] : Palette.label }

    /// "40–60%", with the own beats when they are known.
    private func range(_ zone: ZoneGuide) -> String {
        guard let anchors, let own = HeartZone(rawValue: zone.number) else { return zone.rangeText }
        let beats = anchors.bpmRange(of: own)
        let text: String? = switch (beats.low, beats.high) {
        case (let low?, let high?): "\(low)–\(high)\u{00A0}bpm"
        case (let low?, nil): "≥ \(low)\u{00A0}bpm"
        case (nil, let high?): "≤ \(high)\u{00A0}bpm"
        case (nil, nil): nil
        }
        return text.map { zone.rangeText + " · " + $0 } ?? zone.rangeText
    }
}

// MARK: - Status words

private struct GuideStatusPage: View {
    var body: some View {
        HeraPage(spacing: Space.section) {
            StartText(tr("A word next to a number says where you stand, not whether you did well. The colours follow the words.",
                         "Ein Wort neben einer Zahl sagt, wo du stehst, und nicht, ob du etwas gut gemacht hast. Die Farben folgen den Wörtern."))
            ForEach(StatusTopic.shown) { topic in
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(topic.title)
                    GuideWords(words: topic.words)
                }
            }
        }
        .navigationTitle(tr("The words next to a number", "Die Wörter neben einer Zahl"))
        .inlineNavigationTitle()
    }
}

// MARK: - Signs and short forms

private struct GuideSignsPage: View {
    var body: some View {
        HeraPage(spacing: Space.section) {
            StartText(tr("Next to a number I write signs instead of words. This is what they mean.",
                         "Neben einer Zahl schreibe ich Zeichen statt Wörter. Das bedeuten sie."))
            ForEach(SignGuide.groups) { group in
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(group.title.text)
                    HeraCard {
                        VStack(alignment: .leading, spacing: Space.medium) {
                            ForEach(group.entries) { entry in
                                if entry.id != group.entries.first?.id { Hairline() }
                                GuideSignRow(entry: entry)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(SignGuide.title)
        .inlineNavigationTitle()
    }
}

private struct GuideSignRow: View {
    let entry: SignEntry
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Large signs leave no room for the words next to them.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.small))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.medium))
        layout {
            HStack(spacing: 4) { ForEach(entry.marks, id: \.self) { mark in sign(mark) } }
                .font(.title3.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: typeSize.isAccessibilitySize ? nil : 64, alignment: .leading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                Text(entry.meaning.text).font(.subheadline).foregroundStyle(Palette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func sign(_ mark: StatSign.Mark) -> some View {
        switch mark {
        case .text(let text): Text(text.text).foregroundStyle(Palette.text)
        case .symbol(let name): Image(systemName: name).foregroundStyle(mark == StatSign.usual.mark ? Palette.better : Palette.text)
        }
    }
}

// MARK: - Glossary

private struct GuideGlossaryPage: View {
    @State private var query = ""

    private struct Letter: Identifiable {
        let id: String
        var entries: [GlossaryEntry]
    }

    /// Entries under their first letter. "Ö" stands with "O".
    private var letters: [Letter] {
        let words = GuideSearch.fold(query).split(separator: " ").map(String.init)
        var result: [Letter] = []
        for entry in GlossaryEntry.sorted {
            let all = GuideSearch.fold(([entry.term.en, entry.term.de] + entry.aliases).joined(separator: " "))
            guard words.allSatisfy(all.contains) else { continue }
            let first = entry.term.text.first.map { String($0).folding(options: .diacriticInsensitive, locale: nil).uppercased() } ?? "#"
            let letter = first.first?.isLetter == true ? first : "#"
            if let index = result.firstIndex(where: { $0.id == letter }) { result[index].entries.append(entry) } else { result.append(Letter(id: letter, entries: [entry])) }
        }
        return result
    }

    var body: some View {
        let letters = letters
        return HeraPage(spacing: Space.section) {
            ForEach(letters) { letter in
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(letter.id)
                    StartList(items: letter.entries, inset: Space.large) { entry in
                        NavigationLink { GuideWordPage(id: entry.id) } label: {
                            HStack(spacing: Space.medium) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.term.text).font(.body.weight(.medium)).foregroundStyle(Palette.text)
                                    Text(entry.text.text).font(.footnote).foregroundStyle(Palette.label).lineLimit(2)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: Space.small)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.axis).accessibilityHidden(true)
                            }
                            .padding(.vertical, Space.small)
                            .frame(minHeight: 52)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if letters.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: tr("Nothing found", "Nichts gefunden"), message: tr("Try a shorter word.", "Versuch es mit einem kürzeren Wort."))
            }
        }
        .modifier(GuideSearchField(text: $query, prompt: tr("Search a word", "Begriff suchen")))
        .autocorrectionDisabled()
        .navigationTitle(tr("Glossary", "Glossar"))
        .inlineNavigationTitle()
    }
}

private struct GuideWordPage: View {
    let id: String
    @Environment(AppModel.self) private var app

    var body: some View {
        if let entry = GlossaryEntry.entry(id) {
            let related = entry.related.filter { $0.isOffered(hasData: !app.health[$0].isEmpty) }
            HeraPage(spacing: Space.section) {
                GuideText(parts: [(entry.term.text, entry.text.text)])
                if !related.isEmpty {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        SectionTitle(tr("Where you meet it", "Wo du es wiederfindest"))
                        GuideList(rows: related.map { metric in
                            GuideRow(.metric(metric), symbol: metric.symbol, title: metric.title, preview: MetricGuide.guide(for: metric).whatItIs.text)
                        })
                    }
                }
            }
            .navigationTitle(entry.term.text)
            .inlineNavigationTitle()
        } else {
            HeraPage {
                EmptyHint(hera: .uncertain, symbol: "character.book.closed", title: tr("This word is gone", "Diesen Begriff gibt es nicht mehr"),
                          message: tr("The glossary shows every word that is there now.", "Im Glossar stehen alle Begriffe, die es jetzt gibt."),
                          actionTitle: tr("Open the glossary", "Glossar öffnen")) { app.open(.guideTopic(.glossary)) }
                    .padding(.top, Space.section)
            }
        }
    }
}

// MARK: - Other apps

private struct GuideComparePage: View {
    @State private var maker: ComparisonNote.Maker = .apple

    var body: some View {
        HeraPage(spacing: Space.section) {
            GuideTips(title: tr("Three reasons and a tip", "Drei Gründe und ein Tipp"), tips: ComparisonNote.reasons, tint: Palette.info)
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Number by number", "Zahl für Zahl"))
                ChipRow(items: ComparisonNote.Maker.allCases, selection: $maker, title: { $0.name })
                    .padding(.horizontal, -Space.large)
                GuideText(parts: notes.map { ($0.metric.title, $0.text.text) })
            }
            GuideSourcesCard(sources: sources)
        }
        .navigationTitle(tr("Other apps", "Andere Apps"))
        .inlineNavigationTitle()
    }

    private var notes: [ComparisonNote] { ComparisonNote.all.filter { $0.maker == maker } }

    private var sources: [GuideSource] {
        var seen: Set<String> = []
        return notes.flatMap(\.sources).filter { seen.insert($0.address).inserted }
    }
}

// MARK: - Sources

private struct GuideSourcesPage: View {
    @State private var sources: [GuideSource] = []

    var body: some View {
        HeraPage(spacing: Space.section) {
            StartText(tr("Hera's texts and formulas rest on these studies, guidelines and help pages. They are written by others and open in your browser.",
                         "Heras Texte und Formeln stützen sich auf diese Studien, Leitlinien und Hilfeseiten. Sie stammen von anderen und öffnen sich im Browser."))
            if sources.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(Space.section) } else { GuideSourcesCard(sources: sources) }
        }
        .navigationTitle(GuideHeading.sources.title)
        .inlineNavigationTitle()
        .task { if sources.isEmpty { sources = await Task.detached { GuideIndex.sources }.value } }
    }
}
