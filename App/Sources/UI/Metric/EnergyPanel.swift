import SwiftUI
import HeraCore

/// Energy: what the night gave, what the day took, and where it goes until bedtime.
struct EnergyPanel: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app

    private var energy: EnergyDay { record.energy }
    /// Only for today, and only while the evening is still ahead.
    private var forecast: EnergyForecast? { app.isToday ? app.health.tonight.forecast : nil }

    var body: some View {
        curve
        balance
        MetricReasons(card: app.scoreCard(.energy, in: record), footnote: energy.drainLine)
        MetricPanel(tr("Good to know", "Gut zu wissen")) { MetricNote(EnergyDay.meaning) }
    }

    // MARK: Curve

    private var points: [DayCurve.Point] {
        var points = energy.curve.map { DayCurve.Point(date: $0.date, value: $0.value) }
        guard let forecast, let last = points.last else { return points }
        // The dashed line starts where the solid one ends.
        points += [DayCurve.Point(date: last.date.addingTimeInterval(1), value: last.value, isForecast: true)]
        points += forecast.curve.filter { $0.date > last.date }.map { DayCurve.Point(date: $0.date, value: $0.value, isForecast: true) }
        return points
    }

    private var curve: some View {
        let points = points
        let detail = forecast == nil ? nil : tr("Dashed: how it may go on", "Gestrichelt: so könnte es weitergehen")
        return MetricPanel(tr("Through the day", "Durch den Tag"), detail: detail) {
            if let first = points.first, let last = points.last, last.date > first.date {
                DayCurve(points: points, colors: ScoreKind.energy.gradient, domain: first.date...last.date)
                    .accessibilityLabel(tr("Energy through the day", "Energie durch den Tag"))
                Hairline()
                MetricFacts(facts: facts)
                if let forecast { MetricNote(forecast.text) }
                if energy.isEstimated {
                    let share = HeraFormat.number(100 * energy.measuredShare)
                    MetricNote(tr("Rough estimate: only \(share)% of the last 24 hours was measured.",
                                  "Grobe Schätzung: Nur \(share)\u{00A0}% der letzten 24 Stunden wurden gemessen."))
                }
            } else {
                Text(energy.summary).font(.subheadline).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var facts: [MetricFact] {
        var facts: [MetricFact] = []
        if let value = energy.wakeValue {
            let time = energy.wakeTime.map { ClockTime($0, timeZone: record.timeZone).text }
            facts.append(MetricFact(title: tr("When you woke up", "Beim Aufwachen"), value: MetricID.energy.text(value), detail: time.map { tr("at \($0)", "um \($0)") }))
        }
        if let value = energy.score.value {
            facts.append(MetricFact(title: app.isToday ? tr("Now", "Jetzt") : tr("End of the day", "Am Ende des Tages"), value: MetricID.energy.text(value)))
        }
        if let forecast { facts.append(MetricFact(title: tr("At bedtime", "Zur Schlafenszeit"), value: "≈ " + MetricID.energy.text(forecast.atBedtime))) }
        return facts
    }

    // MARK: Charged and drained

    @ViewBuilder private var balance: some View {
        let charged = drivers([.charge, .mindful]), drained = drivers([.awake, .strain, .stress, .focus])
        if !charged.isEmpty || !drained.isEmpty {
            let most = max((charged + drained).map { abs(energy.flows.effect($0)) }.max() ?? 1, 1)
            MetricPanel(tr("Charged and drained", "Geladen und verbraucht"), detail: tr("Points since the start of the night", "Punkte seit Beginn der Nacht")) {
                if !charged.isEmpty { group(tr("Charged", "Geladen"), charged, most, Palette.better) }
                if !charged.isEmpty, !drained.isEmpty { Hairline() }
                if !drained.isEmpty { group(tr("Drained", "Verbraucht"), drained, most, ScoreKind.energy.ink) }
            }
        }
    }

    private func drivers(_ all: [EnergyDriver]) -> [EnergyDriver] {
        all.filter { abs(energy.flows.effect($0)) >= 0.5 }.sorted { abs(energy.flows.effect($0)) > abs(energy.flows.effect($1)) }
    }

    @ViewBuilder private func group(_ title: String, _ drivers: [EnergyDriver], _ most: Double, _ tint: Color) -> some View {
        Text(title).font(.footnote.weight(.medium)).foregroundStyle(Palette.label)
        ForEach(drivers, id: \.self) { driver in
            let effect = energy.flows.effect(driver)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(driver.title).foregroundStyle(Palette.body)
                    Spacer(minLength: Space.small)
                    Text(HeraFormat.signed(effect)).fontWeight(.semibold).foregroundStyle(Palette.text).monospacedDigit()
                }
                .font(.subheadline)
                MetricAmountBar(value: abs(effect), end: most, tint: tint, height: 9)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
