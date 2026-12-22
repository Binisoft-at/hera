import SwiftUI
import HeraCore

/// The chart with its ranges. The arrows move by one whole range; the calendar jumps to any day.
struct MetricHistoryCard: View {
    let metric: MetricID

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("metric.range") private var range = ChartRange.month
    /// Last day of the chart. nil = today, so the page moves on after midnight.
    @State private var end: DayKey?
    /// Worked out next to the page: every day of it looks at the 60 days before.
    @State private var band: (request: BandRequest, value: UsualBand)?

    private struct BandRequest: Equatable {
        let metric: MetricID
        let from: DayKey
        let to: DayKey
        let version: Int
        /// Of the chosen day: its record can arrive after the page.
        let chosen: UsualRange?

        func showsSameDays(as other: BandRequest) -> Bool { metric == other.metric && from == other.from && to == other.to }
    }

    private var today: DayKey { DayKey(Date()) }
    private var last: DayKey { min(end ?? today, today) }

    var body: some View {
        let series = app.health[metric]
        let data = ChartData.make(series, metric: metric, range: range, end: last)
        let request = BandRequest(metric: metric, from: data.from, to: data.to, version: app.health.version, chosen: knownRange(in: app.health.records[app.day]))
        let usual = shownBand(for: request)
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("History", "Verlauf"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    TrendChart(metric: metric, data: data, usual: usual)
                    if data.points.isEmpty { jump(series, data) }
                    controls(series, data)
                    Text(caption(data, hasBand: !usual.points.isEmpty))
                        .font(.caption)
                        .foregroundStyle(Palette.label)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                    if metric == .alcohol { AlcoholWeek(average: data.average) }
                }
            }
        }
        .onChange(of: app.day) { _, day in show(day, data) }
        .onChange(of: metric) { end = nil }
        .onAppear { show(app.day, data) }
        .task(id: request) { await loadBand(request, series) }
    }

    /// The band of other days would lie beside the line; for a moment there is none.
    private func shownBand(for request: BandRequest) -> UsualBand {
        guard let band, band.request.showsSameDays(as: request) else { return UsualBand() }
        return band.value
    }

    /// Only for metrics that are compared with it; a score's "usual" would say nothing.
    private func loadBand(_ request: BandRequest, _ series: MetricSeries) async {
        guard request.metric.info.hasUsualRange, !series.isEmpty else { band = nil; return }
        let kind = app.health.records[app.day]?.recovery.hrvKind
        let known = app.health.records.compactMapValues { record in knownRange(in: record) }
        let value = await Task.detached(priority: .userInitiated) {
            UsualBand(request.metric, series: series, from: request.from, to: request.to, hrvKind: kind, known: known)
        }.value
        guard !Task.isCancelled else { return }
        band = (request, value)
    }

    /// The range the number at the top and the Health Monitor are compared with. nil on days they have no value for.
    private func knownRange(in record: DayRecord?) -> UsualRange? {
        record?.tiles.first { $0.metric == metric && $0.range.value != nil }?.range
    }

    // MARK: Controls

    private func controls(_ series: MetricSeries, _ data: ChartData) -> some View {
        VStack(spacing: Space.small) {
            Picker(tr("Time range", "Zeitraum"), selection: $range.animation(reduceMotion ? nil : .snappy)) {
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
        withAnimation(reduceMotion ? nil : .snappy) { end = next >= today ? nil : next }
    }

    /// Keeps the chosen day inside the chart.
    private func show(_ day: DayKey, _ data: ChartData) {
        guard let days = range.days, day < data.from || day > data.to else { return }
        let next = day + days / 2
        withAnimation(reduceMotion ? nil : .snappy) { end = next >= today ? nil : next }
    }

    // MARK: Words

    @ViewBuilder private func jump(_ series: MetricSeries, _ data: ChartData) -> some View {
        if let latest = series.latest(on: data.from) {
            Button(tr("Go to the last value, \(HeraFormat.day(latest.day, withYear: true))", "Zum letzten Wert, \(HeraFormat.day(latest.day, withYear: true))")) {
                withAnimation(reduceMotion ? nil : .snappy) { end = latest.day }
            }
            .buttonStyle(.hera)
            .frame(maxWidth: .infinity)
        }
    }

    private func span(_ data: ChartData) -> String {
        let isOtherYear = data.from.year != today.year
        let from = HeraFormat.day(data.from, withYear: isOtherYear), to = HeraFormat.day(data.to, withYear: data.to.year != today.year)
        return tr("\(from) to \(to)", "\(from) bis \(to)")
    }

    private func caption(_ data: ChartData, hasBand: Bool) -> String {
        var parts = [caption(data)]
        if data.leavesOutOpenDay { parts.append(tr("Today isn't over, so the average is without it.", "Der heutige Tag läuft noch und zählt nicht zum Schnitt.")) }
        if hasBand { parts.append(tr("The green band shows what was usual for you at the time.", "Das grüne Band zeigt, was jeweils für dich üblich war.")) }
        return parts.joined(separator: " ")
    }

    /// How a point is made, so nobody reads a week as a day.
    private func caption(_ data: ChartData) -> String {
        guard data.bucketDays > 1 else {
            switch metric.info.daily {
            case .sum: return tr("Each point is one day's total.", "Jeder Punkt ist die Summe eines Tages.")
            case .average where metric == .energy: return tr("Each point is the evening of a day.", "Jeder Punkt ist der Stand am Abend.")
            case .average: return tr("Each point is one day.", "Jeder Punkt ist ein Tag.")
            case .latest: return tr("Each point is the last value of a day.", "Jeder Punkt ist der letzte Wert eines Tages.")
            }
        }
        let days = data.bucketDays
        return tr("Each point is the average of \(days) days. Days without data are left out.",
                  "Jeder Punkt ist der Schnitt aus \(days) Tagen. Tage ohne Daten zählen nicht mit.")
    }
}
