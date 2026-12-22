import SwiftUI
import HeraCore

/// What the metric does to the Biological Age: the number that counts, its years, how both moved, and this person's own zones. Only
/// for metrics that count there. Without a value it still shows what one would mean.
struct MetricBioCard: View {
    let metric: MetricID
    let scale: BioScale
    let result: BioAgeResult
    /// Moves here when the years at the top of the page are tapped.
    let focus: AccessibilityFocusState<Bool>.Binding

    @Environment(AppModel.self) private var app

    private var row: BioRow { scale.row }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("In your Biological Age", "In deinem biologischen Alter"), detail: result.window(of: row),
                         actionTitle: tr("Open", "Öffnen")) { app.open(.metric(.biologicalAge)) }
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    if row.value == nil { missing } else { headline }
                    if hasWeeks {
                        BioWeekChart(row: row, result: result)
                        Hairline()
                    }
                    MetricGauge(value: row.value, scale: scale.scale, tint: metric.tint, text: { scale.amount.text($0) },
                                ends: { row.gaugeText($0, gramsPerDrink: scale.amount.gramsPerDrink) })
                    ForEach(scale.lines) { line in lineView(line) }
                    MetricNote(comparison)
                }
            }
        }
    }

    private var missing: some View {
        let reason = app.health[metric].isEmpty ? tr("No value yet.", "Noch kein Wert.")
            : tr("There is no current value that counts here.", "Es gibt keinen aktuellen Wert, der hier zählt.")
        return MetricNote(reason + " " + tr("The scale shows what one would mean for your Biological Age.",
                                            "Die Skala zeigt, was einer für dein biologisches Alter bedeuten würde."))
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.text(gramsPerDrink: scale.amount.gramsPerDrink)).font(.headline).foregroundStyle(Palette.text)
                Spacer(minLength: Space.small)
                if result.hasNumber {
                    if row.years == nil {
                        Text(row.item.status.title).font(.subheadline).foregroundStyle(Palette.label)
                    } else {
                        YearsText(years: row.years)
                    }
                }
            }
            .monospacedDigit()
            if let grams = scale.amount.grams(row.value) {
                Text(grams).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityFocused(focus)
    }

    /// A chart needs at least one week of the last year.
    private var hasWeeks: Bool { result.hasNumber && !BioWeekLine(row, of: result, in: app.health.bioAge, range: .year).points.isEmpty }

    private var comparison: String {
        let promise = tr("It shows what studies link with these values, not a promise.", "Es zeigt, womit Studien diese Werte verbinden, und ist kein Versprechen.")
        return [result.peers(of: row)?.sentence, promise].compactMap { $0 }.joined(separator: " ")
    }

    // MARK: Zones

    private func symbol(_ tone: MetricScale.Tone) -> String {
        switch tone {
        case .good: "arrow.down.circle.fill"
        case .low: "arrow.up.circle.fill"
        default: "minus.circle.fill"
        }
    }

    private func lineView(_ line: BioScale.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Label(line.title, systemImage: symbol(line.tone)).foregroundStyle(line.tone.color(metric.tint))
            Spacer(minLength: Space.medium)
            Text(line.text).foregroundStyle(Palette.body).monospacedDigit().multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.medium))
        .padding(.horizontal, Space.medium)
        .padding(.vertical, 9)
        .background(line.tone.color(metric.tint).opacity(0.1), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
