import SwiftUI
import HeraCore

/// One score or metric, explained from the first sentence to the last source.
struct GuideMetricPage: View {
    let metric: MetricID
    @Environment(AppModel.self) private var app

    var body: some View {
        let guide = MetricGuide.guide(for: metric), notes = ComparisonNote.notes(for: metric)
        return HeraPage(spacing: Space.section) {
            header
            GuideText(parts: [(GuideHeading.whatItIs.title, guide.whatItIs.text), (GuideHeading.whyItMatters.title, guide.whyItMatters.text)])
            if let score = ScoreGuide.guide(for: metric) { GuideMethod(score: score, tint: metric.tint) }
            if !guide.howToImprove.isEmpty { GuideTips(title: guide.tipKind.title, tips: guide.howToImprove, tint: metric.tint) }
            if let topic = StatusTopic.topic(for: metric) {
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(tr("The words next to the number", "Die Wörter neben der Zahl"), detail: topic.title == metric.title ? nil : topic.title)
                    GuideWords(words: topic.words)
                }
            }
            GuideText(parts: details(guide))
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(GuideHeading.otherApps.title)
                    GuideText(parts: notes.map { ($0.maker.name, $0.text.text) })
                }
            }
            GuideSourcesCard(sources: sources(guide, notes))
        }
        .navigationTitle(metric.title)
        .inlineNavigationTitle()
    }

    private var header: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: metric.symbol, tint: metric.tint, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ScoreGuide.guide(for: metric)?.question.text ?? metric.info.group.title).font(.subheadline).foregroundStyle(Palette.body)
                        Text(latest).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                Button { app.open(.metric(metric)) } label: {
                    Label(tr("Show my values", "Meine Werte ansehen"), systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).tint(Palette.accent)
            }
        }
    }

    private var latest: String {
        let today = DayKey(Date())
        guard let last = app.health.series[metric]?.latest(on: today) else { return tr("No value yet", "Noch kein Wert") }
        let date = HeraFormat.day(last.day, withYear: last.day.year != today.year)
        let day = last.day == today ? tr("today", "heute") : last.day == today - 1 ? tr("yesterday", "gestern") : date
        return app.health.glance(metric, on: last.day).valueText + ", " + day
    }

    private func details(_ guide: MetricGuide) -> [(title: String, text: String)] {
        let all: [(title: String, text: String)] = [(GuideHeading.howFast.title, guide.howFast.text), (GuideHeading.howHeraGetsIt.title, guide.howHeraGetsIt.text),
                                                    (GuideHeading.goodToKnow.title, guide.goodToKnow.text)]
        return all.filter { !$0.text.isEmpty }
    }

    private func sources(_ guide: MetricGuide, _ notes: [ComparisonNote]) -> [GuideSource] {
        var seen: Set<String> = []
        return (guide.sources + notes.flatMap(\.sources)).filter { seen.insert($0.address).inserted }
    }
}

/// How a score is made: steps, parts with their weight, what is left out, an example and the version of the formula.
private struct GuideMethod: View {
    let score: ScoreGuide
    let tint: Color

    var body: some View {
        Group {
            GuideTips(title: GuideHeading.howItIsCalculated.title, tips: score.steps, tint: tint, isNumbered: true)
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("What goes into it", "Was hineinfließt"))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.large) {
                        ForEach(score.parts) { part in row(part) }
                    }
                }
            }
            GuideText(parts: [(tr("An example", "Ein Beispiel"), score.example.text)])
            if !score.notIncluded.isEmpty { GuideTips(title: GuideHeading.notIncluded.title, tips: score.notIncluded, tint: Palette.label) }
            VStack(alignment: .leading, spacing: 4) {
                Text(ScoreGuide.honesty.text)
                Text(score.versionText)
            }
            .font(.footnote).foregroundStyle(Palette.label).padding(.horizontal, 4)
        }
    }

    private func row(_ part: ScorePart) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(part.title.text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                Spacer(minLength: Space.small)
                if let weight = part.weight { Text(tr("\(weight)%", "\(weight)\u{00A0}%")).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(tint) }
            }
            if let weight = part.weight { SegmentBar(share: Double(weight) / 100, tint: tint, segments: 20) }
            Text(part.text.text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
