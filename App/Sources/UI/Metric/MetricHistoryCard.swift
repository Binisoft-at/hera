import SwiftUI
import HeraCore

/// The chart with its ranges. The arrows move by one whole range; the calendar jumps to any day.
struct MetricHistoryCard: View {
    let metric: MetricID

    @Environment(AppModel.self) private var app
    @AppStorage("metric.range") private var range = ChartRange.month
    /// Last day of the chart. nil = today, so the page moves on after midnight.
    @State private var end: DayKey?

    private var today: DayKey { DayKey(Date()) }
    private var last: DayKey { min(end ?? today, today) }

    var body: some View {
        let series = app.health[metric]
        let data = ChartData.make(series, metric: metric, range: range, end: last)
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("History", "Verlauf"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    TrendChart(metric: metric, data: data, usual: usual)
                    if data.points.isEmpty { jump(series, data) }
                    controls(series, data)
                    Text(caption(data))
                        .font(.caption)
                        .foregroundStyle(Palette.label)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .onChange(of: app.day) { _, day in show(day, data) }
        .onChange(of: metric) { end = nil }
        .onAppear { show(app.day, data) }
    }

    /// Only for metrics that are compared with it; a score's "usual" would say nothing.
    private var usual: ClosedRange<Double>? {
        metric.info.hasUsualRange ? app.health.glance(metric, on: app.day).usual : nil
    }

    // MARK: Controls

    private func controls(_ series: MetricSeries, _ data: ChartData) -> some View {
        VStack(spacing: Space.small) {
            Picker(tr("Time range", "Zeitraum"), selection: $range.animation(.snappy)) {
                ForEach(ChartRange.allCases) { item in
                    Text(item.title).tag(item).accessibilityLabel(item.spokenTitle)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack(spacing: 0) {
                arrow("chevron.left", tr("Earlier", "Früher"), isOff: isAtStart(series, data)) { move(-1) }
                Button { app.open(.dayPicker) } label: {
                    Label(span(data), systemImage: "calendar")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Palette.body)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(tr("Choose a day", "Tag wählen"))
                arrow("chevron.right", tr("Later", "Später"), isOff: last >= today) { move(1) }
            }
        }
    }

    private func arrow(_ symbol: String, _ label: String, isOff: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(Palette.body)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isOff)
        .opacity(isOff ? 0.3 : 1)
        .accessibilityLabel(label)
    }

    private func isAtStart(_ series: MetricSeries, _ data: ChartData) -> Bool {
        guard range.days != nil, let first = series.first else { return true }
        return data.from <= first
    }

    private func move(_ direction: Int) {
        guard let days = range.days else { return }
        let next = last + direction * days
        withAnimation(.snappy) { end = next >= today ? nil : next }
    }

    /// Keeps the chosen day inside the chart.
    private func show(_ day: DayKey, _ data: ChartData) {
        guard let days = range.days, day < data.from || day > data.to else { return }
        let next = day + days / 2
        withAnimation(.snappy) { end = next >= today ? nil : next }
    }

    // MARK: Words

    @ViewBuilder private func jump(_ series: MetricSeries, _ data: ChartData) -> some View {
        if let latest = series.latest(on: data.from) {
            Button(tr("Go to the last value, \(HeraFormat.day(latest.day, withYear: true))", "Zum letzten Wert, \(HeraFormat.day(latest.day, withYear: true))")) {
                withAnimation(.snappy) { end = latest.day }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
            .frame(maxWidth: .infinity)
        }
    }

    private func span(_ data: ChartData) -> String {
        let isOtherYear = data.from.year != today.year
        let from = HeraFormat.day(data.from, withYear: isOtherYear), to = HeraFormat.day(data.to, withYear: data.to.year != today.year)
        return tr("\(from) to \(to)", "\(from) bis \(to)")
    }

    /// How a point is made, so nobody reads a week as a day.
    private func caption(_ data: ChartData) -> String {
        guard data.bucketDays > 1 else {
            switch metric.info.daily {
            case .sum: return tr("Each point is one day's total.", "Jeder Punkt ist die Summe eines Tages.")
            case .average: return tr("Each point is one day.", "Jeder Punkt ist ein Tag.")
            case .latest: return tr("Each point is the last value of a day.", "Jeder Punkt ist der letzte Wert eines Tages.")
            }
        }
        let days = data.bucketDays
        return tr("Each point is the average of \(days) days. Days without data are left out.",
                  "Jeder Punkt ist der Schnitt aus \(days) Tagen. Tage ohne Daten zählen nicht mit.")
    }
}
