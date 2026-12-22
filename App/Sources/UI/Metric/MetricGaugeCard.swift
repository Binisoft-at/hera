import SwiftUI
import HeraCore

extension MetricScale.Tone {
    /// `tint` belongs to the metric. The zone's title always says the same in words.
    func color(_ tint: Color) -> Color {
        switch self {
        case .good: Palette.better
        case .middle: Palette.label
        case .low: Palette.worse
        case .different: Palette.info
        case .amount: tint
        }
    }
}

/// The row of ticks with the ends of the scale and the value below its tick.
struct MetricGauge: View {
    let value: Double?
    let scale: MetricScale
    let tint: Color
    let text: (Double) -> String
    /// Shorter words for both ends. With them the value has no label, for a card that already says it above.
    var ends: ((Double) -> String)?

    var body: some View {
        VStack(spacing: 6) {
            TickGaugeView(value: value, range: scale.range, color: { shade($0) })
            labels
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Scale from \(text(scale.range.lowerBound)) to \(text(scale.range.upperBound))",
                               "Skala von \(text(scale.range.lowerBound)) bis \(text(scale.range.upperBound))"))
        .accessibilityValue(value.map { "\(text($0)), \(scale.zone(at: $0)?.title ?? "")" } ?? tr("No data", "Keine Daten"))
    }

    private func shade(_ place: Double) -> Color {
        guard let zone = scale.zone(at: place) else { return Palette.track }
        let color = zone.tone.color(tint)
        // One colour for an amount: it gets stronger from zone to zone.
        guard zone.tone == .amount, scale.zones.count > 1 else { return color }
        return color.opacity(0.45 + 0.55 * Double(zone.step) / Double(scale.zones.count - 1))
    }

    private var place: Double? {
        value.flatMap { Geometry.fraction($0, scale.range.lowerBound, scale.range.upperBound) }
    }

    private var labels: some View {
        let share = ends == nil ? place : nil, short = ends ?? text
        return ZStack {
            HStack {
                Text(short(scale.range.lowerBound)).opacity((share ?? 1) < 0.22 ? 0 : 1)
                Spacer()
                Text(short(scale.range.upperBound)).opacity((share ?? 0) > 0.78 ? 0 : 1)
            }
            .foregroundStyle(Palette.axis)
            if let share, let value {
                // Two flexible gaps put the label under its tick without measuring anything.
                MetricMarkerRow(share: share) {
                    Text(text(value)).fontWeight(.semibold).foregroundStyle(Palette.text)
                }
            }
        }
        .font(.caption)
        .monospacedDigit()
        .lineLimit(1)
    }
}

/// Centres its content at a share of the width and keeps it inside.
private struct MetricMarkerRow: Layout {
    let share: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: proposal.width ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let label = subviews.first else { return }
        let size = label.sizeThatFits(.unspecified)
        let wanted = bounds.minX + bounds.width * CGFloat(share) - size.width / 2
        let x = min(max(wanted, bounds.minX), max(bounds.minX, bounds.maxX - size.width))
        label.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(size))
    }
}

/// Where today's value lies on its scale, in one sentence. Not there for metrics without a scale.
struct MetricGaugeCard: View {
    let metric: MetricID

    @Environment(AppModel.self) private var app
    @State private var showsWords = false

    /// The scale with everything it is compared with: the usual range, the usual week or people of the same age.
    @MainActor static func scale(for metric: MetricID, glance: MetricGlance, app: AppModel) -> MetricScale? {
        let record = app.health.records[app.day], profile = app.store.person.profile
        let load: LoadSummary? = switch metric {
        case .cardioLoad: record?.cardioLoad
        case .muscularLoad: record?.muscularLoad
        default: nil
        }
        return MetricScale.of(metric, usual: glance.usual, load: load, age: profile.age(on: app.day), sex: profile.sex)
    }

    var body: some View {
        let glance = app.health.glance(metric, on: app.day)
        if glance.value != nil, let scale = Self.scale(for: metric, glance: glance, app: app) {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    MetricGauge(value: glance.value, scale: scale, tint: metric.tint) { metric.text($0, withUnit: false) }
                    Text(sentence(glance, scale))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if let more = background(glance) {
                        Text(more).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                    }
                    if let topic = StatusTopic.topic(for: metric) {
                        DisclosureGroup(isExpanded: $showsWords) {
                            words(topic).padding(.top, Space.small)
                        } label: {
                            Text(tr("What the words mean", "Was die Wörter bedeuten")).font(.footnote.weight(.medium)).foregroundStyle(Palette.accent)
                        }
                        .tint(Palette.accent)
                    }
                }
            }
        }
    }

    // MARK: Words

    private func sentence(_ glance: MetricGlance, _ scale: MetricScale) -> String {
        guard let value = glance.value else { return tr("No value on this day.", "Kein Wert an diesem Tag.") }
        let title = metric.title
        if metric.info.hasUsualRange { return glance.range.sentence(metric) }
        if metric == .vo2Max, let rating = rating(value) { return "\(title): \(rating.level.title). \(rating.text)." }
        guard let zone = scale.zone(at: value) else { return "\(title): \(glance.valueText)" }
        return "\(title): \(zone.title)"
    }

    private func background(_ glance: MetricGlance) -> String? {
        guard let value = glance.value else { return nil }
        let record = app.health.records[app.day]
        switch metric {
        case .strain: return record.flatMap { StrainText.range(of: $0.strain.score) }.map { tr("Estimated: \($0)", "Geschätzt: \($0)") }
        case .recovery: return record?.recovery.likelyRange
        case .cardioLoad: return record?.cardioLoad.text
        case .muscularLoad: return record?.muscularLoad.text
        case .heartRateRecovery: return HeartRateRecovery.Level(bpm: value.rounded()).note
        case .sleepBank: return record?.night?.bank.explanation
        case .sleepRegularity: return record?.night?.regularity.explanation
        case .vo2Max: return tr("Compared with people of your age and sex. The watch only estimates it.",
                                "Verglichen mit Menschen in deinem Alter und Geschlecht. Die Uhr schätzt den Wert nur.")
        default: return metric.info.hasUsualRange ? glance.range.background(metric) : nil
        }
    }

    private func rating(_ value: Double) -> VO2MaxRating? {
        let profile = app.store.person.profile
        guard let age = profile.age(on: app.day), let sex = profile.sex else { return nil }
        return VO2MaxRating(vo2Max: value, age: age, sex: sex)
    }

    private func words(_ topic: StatusTopic) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            ForEach(topic.words) { word in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(word.word.text).font(.footnote.weight(.semibold)).foregroundStyle(Palette.text)
                        Spacer(minLength: Space.small)
                        if let range = word.range { Text(range.text).font(.footnote).foregroundStyle(Palette.label).monospacedDigit() }
                    }
                    Text(word.meaning.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
