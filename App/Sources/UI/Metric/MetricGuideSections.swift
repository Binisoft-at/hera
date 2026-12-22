import SwiftUI
import HeraCore

/// What the metric is, why it matters, what helps and how fast it moves. The words come from the guide.
struct MetricGuideSections: View {
    let metric: MetricID

    var body: some View {
        let guide = MetricGuide.guide(for: metric)
        VStack(alignment: .leading, spacing: Space.section) {
            VStack(alignment: .leading, spacing: Space.medium) {
                // Without the name: it stands at the top of the page, and most names need an article in German.
                SectionTitle(metric == .biologicalAge ? tr("About Biological Age", "Über das biologische Alter") : tr("In short", "Kurz erklärt"))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.large) {
                        MetricParagraph(title: GuideHeading.whatItIs.title, text: guide.whatItIs.text)
                        MetricParagraph(title: GuideHeading.whyItMatters.title, text: guide.whyItMatters.text)
                    }
                }
                if guide.howToImprove.isEmpty { more(guide) }
            }
            if !guide.howToImprove.isEmpty {
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(guide.tipKind.title)
                    HeraCard {
                        VStack(alignment: .leading, spacing: Space.large) {
                            ForEach(guide.howToImprove) { tip in MetricTipRow(tip: tip, tint: metric.symbolTint) }
                        }
                    }
                    more(guide)
                }
            }
        }
    }

    private func more(_ guide: MetricGuide) -> some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.large) {
                MetricParagraph(title: GuideHeading.howFast.title, text: guide.howFast.text, symbol: "clock.arrow.circlepath", tint: metric.symbolTint)
                MetricParagraph(title: GuideHeading.goodToKnow.title, text: guide.goodToKnow.text, symbol: "lightbulb", tint: metric.symbolTint)
            }
        }
    }
}

extension MetricID {
    /// For symbols that only stand next to a text. A metric without a colour of its own has the accent, and that means "tap here".
    var symbolTint: Color { scoreKind == nil && info.group == .scores ? Palette.label : tint }
}

/// A small heading with a paragraph.
struct MetricParagraph: View {
    let title: String
    let text: String
    var symbol: String?
    var tint: Color = Palette.label

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: Space.small) {
                if let symbol { Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true) }
                Text(title).foregroundStyle(Palette.text)
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Palette.body)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Symbol, title and one or two sentences.
struct MetricTipRow: View {
    let tip: GuideTip
    let tint: Color
    /// For steps that have an order.
    var number: Int?

    var body: some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: tip.symbol, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(number.map { "\($0). \(tip.title.text)" } ?? tip.title.text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.text)
                Text(tip.text.text)
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - How Hera calculates it

/// The method, open for everybody: steps, parts with weights and the chosen day's values, what is left out, an example,
/// the engine's version and the sources.
struct MetricMethod: View {
    let metric: MetricID

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOpen = false

    private var score: ScoreGuide? { ScoreGuide.guide(for: metric) }

    private var card: ScoreCard? {
        guard let kind = metric.scoreKind, let record = app.health.records[app.day] else { return nil }
        return record.card(kind)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(score == nil ? GuideHeading.howHeraGetsIt.title : GuideHeading.howItIsCalculated.title)
            if let score {
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.large) {
                        MetricParagraph(title: score.question.text, text: MetricGuide.guide(for: metric).howHeraGetsIt.text)
                        toggle
                        if isOpen { MetricMethodDetails(metric: metric, guide: score, card: card) }
                    }
                }
            } else {
                HeraCard {
                    Text(MetricGuide.guide(for: metric).howHeraGetsIt.text)
                        .font(.subheadline)
                        .foregroundStyle(Palette.body)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            MetricComparisons(metric: metric)
            MetricSources(sources: MetricGuide.guide(for: metric).sources)
        }
        .onChange(of: metric) { isOpen = false }
    }

    private var toggle: some View {
        Button { withAnimation(reduceMotion ? nil : .snappy) { isOpen.toggle() } } label: {
            HStack {
                Text(isOpen ? tr("Show less", "Weniger zeigen") : tr("Show every step", "Jeden Schritt zeigen"))
                Spacer()
                Image(systemName: "chevron.down").rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Palette.accent)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct MetricMethodDetails: View {
    let metric: MetricID
    let guide: ScoreGuide
    let card: ScoreCard?

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.large) {
            ForEach(Array(guide.steps.enumerated()), id: \.element.id) { index, step in
                MetricTipRow(tip: step, tint: metric.symbolTint, number: index + 1)
            }
            Hairline()
            heading(tr("The parts", "Die Teile"))
            ForEach(guide.parts) { part in partRow(part) }
            if let card { certainty(card) }
            Hairline()
            heading(GuideHeading.notIncluded.title)
            ForEach(guide.notIncluded) { tip in MetricTipRow(tip: tip, tint: Palette.label) }
            Hairline()
            MetricParagraph(title: tr("An example", "Ein Beispiel"), text: guide.example.text)
            Text(ScoreGuide.honesty.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
            Text(version).font(.caption).foregroundStyle(Palette.axis)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
    }

    /// The version that made the number, or the one the text describes when there is no number.
    private var version: String {
        let engine = card?.result.engine ?? ""
        return engine.isEmpty ? guide.versionText : "Version \(engine)"
    }

    private func partRow(_ part: ScorePart) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            MetricLine {
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    Text(part.title.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    if let weight = part.weight {
                        Text(tr("\(weight)%", "\(weight)\u{00A0}%")).font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
                    }
                }
            } number: {
                if let value = value(part) { Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit() }
            }
            Text(part.text.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// The chosen day's value of a part. Biological Age shows years, Strain shows points.
    private func value(_ part: ScorePart) -> String? {
        if metric == .biologicalAge {
            guard let group = BioGroup(rawValue: part.id), let result = app.health.currentBioAge else { return nil }
            return BioTexts.years(result.years(of: group))
        }
        if metric == .strain {
            guard let strain = app.health.records[app.day]?.strain, strain.isKnown else { return nil }
            let points = part.id == "cardio" ? strain.cardioPoints : part.id == "muscular" ? strain.muscularPoints : nil
            return points.map { tr("\(HeraFormat.number($0)) points", "\(HeraFormat.number($0)) Punkte") }
        }
        guard let row = card?.rows.first(where: { $0.id == part.id }) else { return nil }
        return row.isAvailable ? row.value : tr("not measured", "nicht gemessen")
    }

    private func certainty(_ card: ScoreCard) -> some View {
        let missing = card.rows.filter { !$0.isAvailable }.map(\.title)
        return VStack(alignment: .leading, spacing: 3) {
            MetricLine {
                Text(tr("How sure this number is", "Wie sicher diese Zahl ist")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
            } number: {
                Text(card.result.confidence.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
            }
            if !missing.isEmpty {
                Text(tr("Missing on this day: \(missing.joined(separator: ", ")).", "An diesem Tag fehlt: \(missing.joined(separator: ", ")).") )
                    .font(.footnote)
                    .foregroundStyle(Palette.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Why another app shows another number, one line per maker.
private struct MetricComparisons: View {
    let metric: MetricID
    @State private var open: Set<String> = []

    var body: some View {
        let notes = ComparisonNote.notes(for: metric)
        if !notes.isEmpty {
            HeraCard {
                VStack(alignment: .leading, spacing: 0) {
                    Text(GuideHeading.otherApps.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(notes) { note in
                        DisclosureGroup(isExpanded: isOpen(note.id)) {
                            VStack(alignment: .leading, spacing: Space.small) {
                                Text(note.text.text).font(.footnote).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                                ForEach(note.sources) { source in MetricSourceRow(source: source) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, Space.small)
                        } label: {
                            Text(verbatim: note.maker.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).frame(minHeight: 44)
                        }
                        .tint(Palette.accent)
                    }
                }
            }
        }
    }

    private func isOpen(_ id: String) -> Binding<Bool> {
        Binding { open.contains(id) } set: { isOn in
            if isOn { open.insert(id) } else { open.remove(id) }
        }
    }
}

/// The studies and help pages behind the texts.
struct MetricSources: View {
    let sources: [GuideSource]
    @State private var isOpen = false

    var body: some View {
        if !sources.isEmpty {
            HeraCard {
                DisclosureGroup(isExpanded: $isOpen) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(sources) { source in MetricSourceRow(source: source) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text(GuideHeading.sources.title + " (\(sources.count))").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                        .frame(minHeight: 44)
                }
                .tint(Palette.accent)
            }
        }
    }
}

struct MetricSourceRow: View {
    let source: GuideSource

    var body: some View {
        if let url = source.url {
            Link(destination: url) {
                Label(source.title.text, systemImage: "arrow.up.right.square")
                    .font(.footnote)
                    .foregroundStyle(Palette.accent)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
        } else {
            Text(source.title.text).font(.footnote).foregroundStyle(Palette.body).padding(.vertical, 4)
        }
    }
}
