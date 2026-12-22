import SwiftUI
import Charts
import HeraCore

/// All tests of one marker. Behind them the range of the report that was valid at the time, at the edge a bar with the bands.
struct BiomarkerChart: View {
    let chart: LabChart
    let marker: Biomarker
    let unit: LabUnit
    /// The newest test of all. Its level gets a line, so that it can be compared with the earlier ones and the range.
    let newest: UUID?
    @State private var touched: Date?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            header
            if chart.dots.isEmpty {
                Text(tr("No test in this time", "Keine Abnahme in dieser Zeit"))
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
                    .frame(maxWidth: .infinity, minHeight: 210)
            } else {
                plot
            }
        }
    }

    private var selected: LabChart.Dot? {
        guard let touched else { return nil }
        let day = DayKey(touched)
        return chart.dots.min { abs($0.day - day) < abs($1.day - day) }
    }

    /// The touched test, or what the coloured field means. The fixed place keeps the chart from jumping.
    private var header: some View {
        HStack(spacing: 6) {
            if let dot = selected {
                Text(dot.text).font(.headline).foregroundStyle(Palette.text)
                Text([HeraFormat.day(dot.day, withYear: true), dot.lab].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(Palette.label)
            } else if !chart.bands.isEmpty {
                RoundedRectangle(cornerRadius: 3).fill(bandColor.opacity(chart.isFromReport ? 0.35 : 1)).frame(width: 14, height: 10)
                Text(chart.isFromReport ? tr("Range on your report", "Bereich in deinem Befund") : tr("Typical, not verified", "Typisch, nicht geprüft"))
                    .font(.footnote).foregroundStyle(Palette.label)
                if hasZone {
                    RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.info, style: StrokeStyle(lineWidth: 1, dash: [2, 2])).frame(width: 14, height: 10)
                    Text(tr("Best zone", "Beste Zone")).font(.footnote).foregroundStyle(Palette.label)
                }
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .monospacedDigit()
        .frame(minHeight: 24)
    }

    private var hasZone: Bool { chart.bestLow != nil || chart.bestHigh != nil }
    private var bandColor: Color { chart.isFromReport ? Palette.better : Palette.track }

    // MARK: Plot

    private var plot: some View {
        Chart {
            ForEach(chart.bands) { band in range(band) }
            ForEach(limits) { limit in limitLine(limit) }
            ForEach(zoneLimits, id: \.self) { value in zoneLine(value) }
            if let dot = chart.dots.last, dot.id == newest { level(dot) }
            ForEach(chart.links) { link in line(link) }
            ForEach(chart.dots) { dot in point(dot) }
            ForEach(barParts) { part in bar(part) }
            if let dot = selected { cursor(dot) }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: chart.from.start()...barEnd)
        .chartYScale(domain: chart.bottom...chart.top)
        .chartYAxis { yAxis }
        .chartXAxis { xAxis }
        .chartXSelection(value: $touched)
        .sensoryFeedback(.selection, trigger: selected?.id)
        .frame(height: 230)
        .animation(.snappy, value: chart)
        .accessibilityLabel(tr("\(marker.name), all tests", "\(marker.name), alle Abnahmen"))
    }

    private func range(_ band: LabChart.Band) -> some ChartContent {
        RectangleMark(xStart: .value("From", band.from.start()), xEnd: .value("To", band.id == chart.bands.last?.id ? barStart : band.to.start()),
                      yStart: .value("Low", band.low ?? chart.bottom), yEnd: .value("High", band.high ?? chart.top))
            .foregroundStyle(bandColor.opacity(chart.isFromReport ? 0.15 : 0.45))
            .accessibilityHidden(true)
    }

    private struct Limit: Identifiable {
        var id: String
        var from: Date
        var to: Date
        var value: Double
    }

    private var limits: [Limit] {
        chart.bands.flatMap { band -> [Limit] in
            let end = band.id == chart.bands.last?.id ? barStart : band.to.start()
            let low = band.low.map { Limit(id: "low-\(band.id)", from: band.from.start(), to: end, value: $0) }
            let high = band.high.map { Limit(id: "high-\(band.id)", from: band.from.start(), to: end, value: $0) }
            return [low, high].compactMap { $0 }
        }
    }

    private func limitLine(_ limit: Limit) -> some ChartContent {
        RuleMark(xStart: .value("From", limit.from), xEnd: .value("To", limit.to), y: .value("Limit", limit.value))
            .foregroundStyle(chart.isFromReport ? Palette.better.opacity(0.7) : Palette.axis.opacity(0.7))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            .accessibilityHidden(true)
    }

    /// Only lines that fit into the picture. The zone never changes the scale.
    private var zoneLimits: [Double] { [chart.bestLow, chart.bestHigh].compactMap { $0 }.filter { $0 > chart.bottom && $0 < chart.top } }

    private func zoneLine(_ value: Double) -> some ChartContent {
        RuleMark(xStart: .value("From", chart.from.start()), xEnd: .value("To", barStart), y: .value("Zone", value))
            .foregroundStyle(Palette.info.opacity(0.7))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
            .accessibilityHidden(true)
    }

    private func level(_ dot: LabChart.Dot) -> some ChartContent {
        RuleMark(xStart: .value("From", chart.from.start()), xEnd: .value("To", barStart), y: .value("Newest", dot.value))
            .foregroundStyle(dot.tone.tint.opacity(0.55))
            .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.5, 4]))
            .accessibilityHidden(true)
    }

    private func line(_ link: LabChart.Link) -> some ChartContent {
        ForEach([link.from, link.to]) { dot in
            LineMark(x: .value("Day", dot.day.start()), y: .value(marker.name, dot.value), series: .value("Part", link.id))
        }
        .foregroundStyle(Palette.axis)
        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: link.isDashed ? [2, 5] : []))
        .accessibilityHidden(true)
    }

    private func point(_ dot: LabChart.Dot) -> some ChartContent {
        PointMark(x: .value("Day", dot.day.start()), y: .value(marker.name, dot.value))
            .symbol { symbol(dot) }
            .annotation(position: .top, spacing: 7) {
                if showsNumbers { Text(number(dot)).font(.caption2.weight(.semibold)).foregroundStyle(Palette.body).monospacedDigit() }
            }
            .accessibilityLabel(HeraFormat.day(dot.day, withYear: true))
            .accessibilityValue(dot.text)
    }

    /// With a handful of tests every point says its number, so nobody has to touch the chart to read it.
    private var showsNumbers: Bool { chart.dots.count <= 4 }

    /// The value without its unit, which stands next to the large number above.
    private func number(_ dot: LabChart.Dot) -> String { dot.text.split(separator: "\u{00A0}").first.map { String($0) } ?? dot.text }

    /// Glows a little in the dark. Hollow when the laboratory only gave a limit.
    private func symbol(_ dot: LabChart.Dot) -> some View {
        let isLast = dot.id == chart.dots.last?.id
        return Circle()
            .fill(dot.isLimit ? Palette.card : dot.tone.tint)
            .overlay { Circle().strokeBorder(dot.isLimit ? dot.tone.tint : Palette.card, lineWidth: 2) }
            .frame(width: isLast ? 15 : 12, height: isLast ? 15 : 12)
            .shadow(color: dot.tone.tint.opacity(scheme == .dark && isLast ? 0.8 : 0), radius: 7)
    }

    private func cursor(_ dot: LabChart.Dot) -> some ChartContent {
        RuleMark(x: .value("Day", dot.day.start()))
            .foregroundStyle(Palette.axis.opacity(0.6))
            .lineStyle(StrokeStyle(lineWidth: 1))
            .accessibilityHidden(true)
    }

    // MARK: Bar with the bands

    private struct BarPart: Identifiable {
        var id: Int
        var low: Double
        var high: Double
        var color: Color
    }

    /// The bar stands in a narrow strip after the last day.
    private var length: TimeInterval { chart.to.end().timeIntervalSince(chart.from.start()) }
    private var barStart: Date { chart.to.end().addingTimeInterval(length * 0.025) }
    private var barEnd: Date { chart.to.end().addingTimeInterval(length * 0.05) }

    private var barParts: [BarPart] {
        guard chart.low != nil || chart.high != nil else { return [] }
        let low = max(chart.low ?? chart.bottom, chart.bottom), high = min(chart.high ?? chart.top, chart.top)
        let gap = (chart.top - chart.bottom) * 0.008
        let outside = chart.isFromReport ? Palette.worse.opacity(0.65) : Palette.track
        let inside = chart.isFromReport ? Palette.better : Palette.axis.opacity(0.7)
        let parts = [BarPart(id: 0, low: chart.bottom, high: low - gap, color: outside), BarPart(id: 1, low: low, high: high, color: inside),
                     BarPart(id: 2, low: high + gap, high: chart.top, color: outside)]
        return parts.filter { $0.high > $0.low }
    }

    private func bar(_ part: BarPart) -> some ChartContent {
        RectangleMark(xStart: .value("From", barStart), xEnd: .value("To", barEnd), yStart: .value("Low", part.low), yEnd: .value("High", part.high))
            .foregroundStyle(part.color)
            .cornerRadius(3)
            .accessibilityHidden(true)
    }

    // MARK: Axes

    private var yAxis: some AxisContent {
        AxisMarks(position: .trailing, values: chart.labels) { value in
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(marker.limit(unit.toCanonical(number), in: unit)).font(.caption2.weight(.medium)).foregroundStyle(Palette.axis).monospacedDigit()
                }
            }
        }
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: ticks) { value in
            AxisValueLabel(anchor: .top) {
                if let date = value.as(Date.self) { Text(label(DayKey(date))).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }

    /// Three dates with enough room, whatever the window is.
    private var ticks: [Date] { [0.12, 0.5, 0.88].map { chart.from.start().addingTimeInterval(length * $0) } }

    private func label(_ day: DayKey) -> String { "\(HeraFormat.month(day.month).prefix(3)) \(day.year)" }
}
