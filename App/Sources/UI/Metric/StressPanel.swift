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
        let info = StressDay.meaning + "\n\n" + tr("Movement is left out: a workout raises the pulse, and that isn't stress.",
                                                 "Bewegung zählt nicht: Training hebt den Puls, und das ist kein Stress.")
        return MetricPanel(tr("Through the day", "Durch den Tag"), info: info) {
            MindfulReader(record: record) { mindful in
                let ribbon = DayRibbon.stress(record, mindful: mindful, bedtime: app.isToday ? app.health.tonight.bedtime?.lightsOut : nil)
                if ribbon.isEmpty {
                    Text(stress.gap?.text ?? tr("Not measured on this day.", "An diesem Tag nicht gemessen."))
                        .font(.subheadline)
                        .foregroundStyle(Palette.label)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    DayRibbonView(ribbon: ribbon, facts: stress.facts(timeZone: record.timeZone), names: app.workoutNames(record), unit: .stress)
                    MetricNote(coverage)
                }
            }
        }
    }

    /// Only when something is missing does it say how much.
    private var coverage: String {
        guard stress.measuredMinutes < stress.possibleMinutes else { return tr("In the gaps you were moving.", "In den Lücken hast du dich bewegt.") }
        return stress.measuredText + " " + tr("Gaps are movement or time without a reading.", "Lücken sind Bewegung oder Zeit ohne Messung.")
    }

    /// One colour in three strengths. The palest still has 3 : 1 on the card, in light and in dark, and the strongest is the clearest in both.
    private static let low = ScoreKind.stress.ink.mix(with: Palette.card, by: 0.3)
    private static let medium = ScoreKind.stress.ink
    private static let high = ScoreKind.stress.ink.mix(with: Palette.text, by: 0.6)

    // MARK: Asleep and awake

    @ViewBuilder private var split: some View {
        if stress.sleepStress != nil || stress.daytimeStress != nil {
            MetricPanel(tr("Night and day", "Nacht und Tag")) {
                if let asleep = stress.sleepStress { row(.sleepStress, tr("Asleep", "Im Schlaf"), asleep) }
                if let awake = stress.daytimeStress { row(.daytimeStress, tr("During the day", "Am Tag"), awake) }
            }
        }
    }

    private func row(_ metric: MetricID, _ title: String, _ value: Double) -> some View {
        Button { app.open(.metric(metric)) } label: {
            VStack(alignment: .leading, spacing: Space.small) {
                MetricLine {
                    Text(title).font(.subheadline).foregroundStyle(Palette.body)
                } number: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                        Text(metric.text(value)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
                        OpensPage()
                    }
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
                level(tr("Low", "Niedrig"), stress.lowMinutes, total, Self.low)
                level(tr("Medium", "Mittel"), stress.mediumMinutes, total, Self.medium)
                level(tr("High", "Hoch"), stress.highMinutes, total, Self.high)
            }
        }
    }

    private func level(_ title: String, _ minutes: Int, _ total: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            MetricLine {
                Text(title).foregroundStyle(Palette.body)
            } number: {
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

extension StressDay {
    /// The lowest, the average and the highest of the day, on Home and above the curve.
    func facts(timeZone: TimeZone) -> [Stat] {
        func stat(_ sign: StatSign, _ point: StressPoint?) -> Stat? {
            point.map { Stat(sign, HeraFormat.number($0.value), detail: ClockTime($0.date, timeZone: timeZone).text) }
        }
        return [stat(.lowest, lowest), (average ?? daytimeStress).map { Stat(.average, HeraFormat.number($0)) }, stat(.highest, highest)].compactMap { $0 }
    }
}
