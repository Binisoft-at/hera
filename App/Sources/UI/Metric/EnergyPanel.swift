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
        let detail = forecast == nil ? nil : tr("Dashed: if the day goes on quietly", "Gestrichelt: wenn der Tag ruhig weitergeht")
        return MetricPanel(tr("Through the day", "Durch den Tag"), detail: detail) {
            if let first = points.first, let last = points.last, last.date > first.date {
                DayCurve(points: points, colors: [ScoreKind.energy.ink], domain: first.date...last.date)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("Energy through the day", "Energie durch den Tag"))
                    .accessibilityValue(spoken)
                Hairline()
                MetricFacts(facts: facts)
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

    private var spoken: String {
        let numbers = facts.map { $0.title + " " + $0.value }.joined(separator: ", ")
        return [numbers, forecast?.text].compactMap { $0 }.joined(separator: ". ")
    }

    private var facts: [MetricFact] {
        var facts: [MetricFact] = []
        if let value = energy.wakeValue, record.isNightRunning != true {
            let time = wokeUp.map { ClockTime($0, timeZone: record.timeZone).text }
            facts.append(MetricFact(title: tr("When you woke up", "Beim Aufwachen"), value: MetricID.energy.text(value), detail: time.map { tr("at \($0)", "um \($0)") }))
        }
        if let value = energy.score.value {
            facts.append(MetricFact(title: app.isToday ? tr("Now", "Jetzt") : tr("End of the day", "Am Ende des Tages"), value: MetricID.energy.text(value)))
        }
        if let forecast { facts.append(MetricFact(title: tr("At bedtime", "Zur Schlafenszeit"), value: "≈ " + MetricID.energy.text(forecast.atBedtime))) }
        return facts
    }

    /// The curve has a point every quarter hour. The page about sleep knows the minute.
    private var wokeUp: Date? {
        guard let time = energy.wakeTime, let exact = record.night?.wokeUp, abs(exact.timeIntervalSince(time)) < 1_800 else { return energy.wakeTime }
        return exact
    }

    // MARK: What is behind it

    /// The points as one sum, from the evening before to now: first what filled it, then what used it.
    @ViewBuilder private var balance: some View {
        let points = energy.pointRows, rows = points.filter { $0.points > 0 } + points.filter { $0.points < 0 }
        if let start = energy.curve.first?.value, let now = energy.score.value, !rows.isEmpty {
            let most = rows.map { abs($0.points) }.max() ?? 1
            let reasons = app.scoreCard(.energy, in: record).rows
            MetricPanel(tr("What is behind it", "Was dahintersteckt"), detail: tr("First what filled it, then what used it", "Erst was auflädt, dann was verbraucht"),
                        info: explanation(rows)) {
                total(tr("Before the night", "Vor der Nacht"), start)
                ForEach(rows) { row in
                    Hairline()
                    if let driver = EnergyDriver(rawValue: row.id) {
                        EnergyRow(driver: driver, value: reasons.first { $0.id == row.id }?.value, points: row.points, most: most)
                    }
                }
                Hairline()
                total(app.isToday ? tr("Now", "Jetzt") : tr("End of the day", "Am Ende des Tages"), now)
            }
        }
    }

    private func total(_ title: String, _ value: Double) -> some View {
        HStack(spacing: Space.small) {
            Text(title).foregroundStyle(Palette.body)
            Spacer(minLength: 0)
            Text(MetricID.energy.text(value)).fontWeight(.semibold).foregroundStyle(Palette.text).monospacedDigit()
            // Every row keeps the room for the arrow, also the rows without a page: so all numbers of the sum end below each other.
            OpensPage().hidden()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func explanation(_ rows: [PointRow]) -> String {
        rows.compactMap { row in EnergyDriver(rawValue: row.id).map { $0.title + ": " + $0.detail } }.joined(separator: "\n\n")
    }
}

/// One thing that filled or used energy. Opens its page when it has one.
private struct EnergyRow: View {
    let driver: EnergyDriver
    /// "7h 11m", as on the page behind the row.
    let value: String?
    let points: Int
    /// The largest amount, so the bars can be compared.
    let most: Int

    @Environment(AppModel.self) private var app

    var body: some View {
        if let metric = driver.metric {
            Button { app.open(.metric(metric)) } label: {
                HStack(spacing: Space.small) {
                    content
                    OpensPage()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: Space.small) {
                content
                OpensPage().hidden()
            }
        }
    }

    private var content: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: driver.metric?.symbol ?? "eye", tint: driver.metric?.tint ?? ScoreKind.energy.ink)
            VStack(alignment: .leading, spacing: Space.small) {
                MetricLine {
                    HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                        Text(driver.title).fontWeight(.medium).foregroundStyle(Palette.text)
                        if let value { Text(value).font(.footnote).foregroundStyle(Palette.label) }
                    }
                } number: {
                    Text(HeraFormat.signed(Double(points))).fontWeight(.semibold).foregroundStyle(points > 0 ? Palette.better : Palette.text)
                }
                .font(.subheadline)
                .monospacedDigit()
                MetricAmountBar(value: Double(abs(points)), end: Double(most), tint: points > 0 ? Palette.better : ScoreKind.energy.ink, height: 9)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
