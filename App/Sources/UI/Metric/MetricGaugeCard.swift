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

    private static let gauge = HeraCore.TickGauge(ticks: 56)

    var body: some View {
        VStack(spacing: Space.small) {
            TickGaugeView(value: value, range: scale.range, color: { shade($0) }, marker: marker, gauge: Self.gauge)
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
        return color.opacity(0.6 + 0.4 * Double(zone.step) / Double(scale.zones.count - 1))
    }

    /// The tick of the value has the full colour, also where the scale around it is still pale.
    private var marker: Color? { value.flatMap { scale.zone(at: $0) }.map { $0.tone.color(tint) } }

    /// The middle of the raised tick, so the number stands exactly below it.
    private var place: Double? {
        value.flatMap { Self.gauge.marker($0, scale.range) }.map { (Double($0) + 0.5) / Double(Self.gauge.ticks) }
    }

    /// "15" and "65" at the ends, also where values have a decimal.
    private func end(_ value: Double) -> String {
        if let ends { return ends(value) }
        let shown = text(value)
        return shown.hasSuffix(",0") || shown.hasSuffix(".0") ? String(shown.dropLast(2)) : shown
    }

    private var labels: some View {
        let share = ends == nil ? place : nil
        return ZStack {
            HStack {
                Text(end(scale.range.lowerBound)).opacity((share ?? 1) < 0.22 ? 0 : 1)
                Spacer()
                Text(end(scale.range.upperBound)).opacity((share ?? 0) > 0.78 ? 0 : 1)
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

/// Where today's value lies on its scale, and what that means. Not there for metrics without a scale.
struct MetricGaugeCard: View {
    let metric: MetricID

    @Environment(AppModel.self) private var app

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
                    if let sentence = sentence(glance) {
                        Text(sentence)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let more = background(glance) {
                        Text(more.keepingTimes).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                    }
                    if let topic = StatusTopic.topic(for: metric) {
                        StatusWordsRow { words(topic) }
                    }
                }
            }
        }
    }

    // MARK: Words

    /// nil when it would only repeat the word next to the big number.
    private func sentence(_ glance: MetricGlance) -> String? {
        if metric.info.hasUsualRange { return glance.range.sentence(metric) }
        return metric == .vo2Max ? glance.value.flatMap(rating).map { $0.text + "." } : nil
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
                    MetricLine {
                        Text(word.word.text).font(.footnote.weight(.semibold)).foregroundStyle(Palette.text)
                    } number: {
                        if let range = word.range { Text(range.text).font(.footnote).foregroundStyle(Palette.label).monospacedDigit() }
                    }
                    Text(word.meaning.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// "What the words mean": one quiet row at the end of a card that opens below itself.
struct StatusWordsRow<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            Button { withAnimation(reduceMotion ? nil : .snappy) { isOpen.toggle() } } label: {
                HStack(spacing: Space.small) {
                    Text(tr("What the words mean", "Was die Wörter bedeuten")).font(.footnote.weight(.medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                }
                .foregroundStyle(Palette.accent)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // Easy to hit, but not taller than its line. The card's own edge is wider than the gap above, so a little more goes off below.
            .padding(.top, -Space.small)
            .padding(.bottom, -Space.medium)
            .accessibilityHint(isOpen ? tr("Hides them", "Blendet sie aus") : tr("Shows them", "Zeigt sie"))
            if isOpen { content.frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}
