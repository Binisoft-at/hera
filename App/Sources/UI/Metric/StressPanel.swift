import SwiftUI
import HeraCore

/// Stress: how activated the body was while it didn't move, quarter hour by quarter hour.
struct StressPanel: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app

    private var stress: StressDay { record.stress }

    var body: some View {
        curve
        split
        levels
        MetricReasons(card: app.scoreCard(.stress, in: record), footnote: stress.pointsLine)
        breaks
    }

    // MARK: Curve

    private var curve: some View {
        let bars = stress.bins.compactMap(bar)
        return MetricPanel(tr("Through the day", "Durch den Tag"), detail: tr("Movement is left out", "Bewegung zählt nicht"), info: StressDay.meaning) {
            if bars.isEmpty {
                Text(stress.gap?.text ?? tr("Not measured on this day.", "An diesem Tag nicht gemessen."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                DayBars(bars: bars, domain: domain)
                    .accessibilityLabel(tr("Stress through the day", "Stress durch den Tag"))
                legend
                Hairline()
                MetricFacts(facts: facts)
                MetricNote(coverage)
            }
        }
    }

    /// Only when something is missing does it say how much.
    private var coverage: String {
        guard stress.measuredMinutes < stress.possibleMinutes else { return tr("In the gaps you were moving.", "In den Lücken hast du dich bewegt.") }
        return stress.measuredText + " " + tr("Gaps are movement or time without a reading.", "Lücken sind Bewegung oder Zeit ohne Messung.")
    }

    private var domain: ClosedRange<Date> {
        let start = stress.window.start
        return start...max(stress.window.end, start.addingTimeInterval(3_600))
    }

    private func bar(_ bin: StressBin) -> DayBars.Bar? {
        guard let value = bin.value else { return nil }
        let color = bin.kind == .asleep ? ScoreKind.sleep.gradient[0].opacity(0.75) : tint(value)
        return DayBars.Bar(start: bin.start, minutes: bin.end.timeIntervalSince(bin.start) / 60, value: value, color: color)
    }

    private func tint(_ value: Double) -> Color {
        switch LevelBand(value) {
        case .low: ScoreKind.stress.gradient[0].opacity(0.55)
        case .medium: ScoreKind.stress.gradient[0]
        case .high: ScoreKind.stress.gradient[1]
        }
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.medium) { marks }
            VStack(alignment: .leading, spacing: 4) { marks }
        }
        .font(.caption)
        .foregroundStyle(Palette.label)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var marks: some View {
        mark(StressBin.Kind.asleep.title, ScoreKind.sleep.gradient[0].opacity(0.75))
        mark(tr("Low", "Niedrig"), ScoreKind.stress.gradient[0].opacity(0.55))
        mark(tr("Medium", "Mittel"), ScoreKind.stress.gradient[0])
        mark(tr("High", "Hoch"), ScoreKind.stress.gradient[1])
    }

    private func mark(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(title)
        }
    }

    private var facts: [MetricFact] {
        var facts: [MetricFact] = []
        if let point = stress.lowest { facts.append(fact(tr("Lowest", "Niedrigster"), point)) }
        if let average = stress.average { facts.append(MetricFact(title: tr("Average", "Schnitt"), value: HeraFormat.number(average))) }
        if let point = stress.highest { facts.append(fact(tr("Highest", "Höchster"), point)) }
        return facts
    }

    private func fact(_ title: String, _ point: StressPoint) -> MetricFact {
        let time = ClockTime(point.date, timeZone: record.timeZone).text
        return MetricFact(title: title, value: HeraFormat.number(point.value), detail: tr("at \(time)", "um \(time)"))
    }

    // MARK: Asleep and awake

    @ViewBuilder private var split: some View {
        if stress.sleepStress != nil || stress.daytimeStress != nil {
            MetricPanel(tr("Asleep and awake", "Im Schlaf und wach")) {
                if let asleep = stress.sleepStress { row(.sleepStress, StressBin.Kind.asleep.title, asleep) }
                if let awake = stress.daytimeStress { row(.daytimeStress, tr("Awake and still", "Wach und ruhig"), awake) }
            }
        }
    }

    private func row(_ metric: MetricID, _ title: String, _ value: Double) -> some View {
        Button { app.open(.metric(metric)) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title).font(.subheadline).foregroundStyle(Palette.body)
                    Spacer(minLength: Space.small)
                    Text(metric.text(value)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.axis).accessibilityHidden(true)
                }
                MetricAmountBar(value: value, end: 100, tint: metric == .sleepStress ? ScoreKind.sleep.ink : ScoreKind.stress.ink, height: 9)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: Levels

    @ViewBuilder private var levels: some View {
        let total = stress.lowMinutes + stress.mediumMinutes + stress.highMinutes
        if total > 0 {
            MetricPanel(tr("Time at each level", "Zeit pro Stufe")) {
                level(tr("Low", "Niedrig"), stress.lowMinutes, total, ScoreKind.stress.gradient[0].opacity(0.55))
                level(tr("Medium", "Mittel"), stress.mediumMinutes, total, ScoreKind.stress.gradient[0])
                level(tr("High", "Hoch"), stress.highMinutes, total, ScoreKind.stress.gradient[1])
            }
        }
    }

    private func level(_ title: String, _ minutes: Int, _ total: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).foregroundStyle(Palette.body)
                Spacer()
                Text(HeraFormat.duration(minutes: Double(minutes))).fontWeight(.semibold).foregroundStyle(Palette.text).monospacedDigit()
            }
            .font(.subheadline)
            MetricAmountBar(value: Double(minutes), end: Double(total), tint: color, height: 9)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Breaks

    @ViewBuilder private var breaks: some View {
        if stress.mindfulMinutes > 0 {
            MetricPanel(MetricID.mindfulMinutes.title) {
                MetricLink(metric: .mindfulMinutes, value: MetricID.mindfulMinutes.text(stress.mindfulMinutes))
                ForEach(stress.mindfulEffects, id: \.start) { effect in
                    MetricNote(ClockTime(effect.start, timeZone: record.timeZone).text + ": " + effect.text)
                }
            }
        }
    }
}
