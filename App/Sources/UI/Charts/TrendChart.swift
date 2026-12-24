import SwiftUI
import Charts
import HeraCore

/// The chart on every detail page: one line or bars, the average as a dotted line with its number at the end, the usual range behind it.
/// Hold a finger on it to read a day.
struct TrendChart: View {
    let metric: MetricID
    let data: ChartData
    /// What was usual at the time, drawn as a soft band that moves with the days.
    var usual = UsualBand()

    @State private var touch: ChartTouch?
    @State private var width: CGFloat = 0
    /// Height of the smallest text, which the dates and the labels in the chart have.
    @ScaledMetric(relativeTo: .caption2) private var smallText: CGFloat = 13
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let point = selected
        VStack(alignment: .leading, spacing: Space.medium) {
            ChartHeader(x: point == nil ? nil : touch?.x, bubble: point.map(bubble)) { header }
            // Days of another time come in softly. A line that bends from one month into the next would show days that never were.
            ZStack {
                Group {
                    if data.points.isEmpty { nothing } else { chart(point).chartReveal() }
                }
                .id("\(metric.rawValue) \(data.from.number) \(data.to.number)")
                .transition(.opacity)
            }
            .frame(height: height)
            .animation(.easeInOut(duration: Motion.standard), value: data.from)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: data.from) { touch = nil }
        .sensoryFeedback(.selection, trigger: point?.id) { _, new in new != nil }
    }

    private var height: CGFloat { width >= ChartSize.wide ? ChartSize.trendWide : ChartSize.trend }

    private var selected: ChartPoint? {
        guard let touch else { return nil }
        return data.points.min { abs(moment($0).timeIntervalSince(touch.date)) < abs(moment($1).timeIntervalSince(touch.date)) }
    }

    // MARK: Header

    @ViewBuilder private var header: some View {
        if let average = data.average {
            let delta = data.previousAverage.map { MetricDelta.comparedWithBefore(average - $0, metric) }
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    StatMark(sign: .average).font(.footnote.weight(.medium)).foregroundStyle(Palette.label)
                    Text(metric.text(average)).font(.title3.weight(.semibold)).fontDesign(.rounded).foregroundStyle(Palette.text).contentTransition(.numericText())
                }
                if let delta { DeltaLabel(delta: delta).font(.footnote.weight(.medium)).foregroundStyle(Palette.label) }
            }
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Average \(metric.text(average))", "Durchschnitt \(metric.text(average))") + (delta.map { ", " + $0.spoken } ?? ""))
        }
    }

    private var nothing: some View {
        Text(tr("No data in this time", "Keine Daten in dieser Zeit"))
            .font(.subheadline)
            .foregroundStyle(Palette.label)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func bubble(_ point: ChartPoint) -> ChartBubble {
        guard data.bucketDays > 1 else {
            // The green sign for "usual", as in the band behind the line.
            return ChartBubble(value: metric.text(point.value), moment: period(point), symbol: "capsule.fill", tint: Palette.better,
                               note: usual.range(on: point.day).map { span($0.lowerBound, $0.upperBound) })
        }
        let days = "\(point.days)/\(min(data.bucketDays, data.to - point.day + 1)) " + tr("days", "Tage")
        return ChartBubble(value: "Ø " + metric.text(point.value), moment: period(point), note: (point.low < point.high ? span(point.low, point.high) + " · " : "") + days)
    }

    private func span(_ low: Double, _ high: Double) -> String { metric.text(low, withUnit: false) + "–" + metric.text(high, withUnit: false) }

    /// "12 June", or "9–15 June" when a point stands for more than one day.
    private func period(_ point: ChartPoint) -> String {
        guard data.bucketDays > 1 else { return HeraFormat.day(point.day) }
        return HeraFormat.days(point.day, min(point.day + (data.bucketDays - 1), data.to))
    }

    // MARK: Chart

    private func chart(_ point: ChartPoint?) -> some View {
        Chart {
            ForEach(bandPoints) { usualArea($0) }
            if data.isBars {
                ForEach(data.points) { bar($0, point) }
            } else {
                ForEach(finished) { area($0) }
                if let zero = metric.info.zero, axis.contains(zero) { zeroLine(zero) }
            }
            if let average = shownAverage { averageLine(average) }
            if !data.isBars {
                ForEach(finished) { line($0) }
                ForEach(dotted) { dot($0) }
                if let last = data.points.last, isRunningUntilToday { newest(last) }
            }
            if point == nil {
                // Above a low bar the words would lie on its neighbours.
                if !data.isBars, let lowest = data.lowest { edge(lowest, .lowest) }
                if let highest = data.highest { edge(highest, .highest) }
            }
            if let point, !data.isBars { cursor(point) }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: data.from.start()...data.to.end())
        .chartYScale(domain: domain)
        .chartYAxis {
            grid
            if let average = shownAverage { badge(average) }
        }
        .chartXAxis { days }
        .chartReading($touch)
        .accessibilityLabel(spoken)
    }

    private var axis: ClosedRange<Double> { (data.axis.first ?? 0)...(data.axis.last ?? 1) }
    /// The dates take their text and a little air from the height, the label of the lowest day its text and the distance to the point.
    private var domain: ClosedRange<Double> {
        let label = 8 + min(smallText, 21)
        return data.bottom(plot: Double(height - smallText - 7), label: Double(label))...axis.upperBound
    }
    private var ink: Color { ChartInk.trend(metric) }
    /// A number that still moves today has only its dot. As the end of the line it would look like a fall every morning.
    private var finished: [ChartPoint] {
        guard let last = data.points.last, goesOn(last) else { return data.points }
        return Array(data.points.dropLast())
    }
    /// Every point while there are few, otherwise only what isn't in the line.
    private var dotted: [ChartPoint] { data.points.count <= 40 ? data.points : Array(data.points.dropFirst(finished.count)) }
    /// One day is its own average.
    private var shownAverage: Double? { data.points.count > 1 ? data.average : nil }

    /// Its day isn't over, so its number isn't one of the others yet.
    private func goesOn(_ point: ChartPoint) -> Bool { data.leavesOutOpenDay && point.day == DayKey(Date()) }

    private var isRunningUntilToday: Bool {
        let today = DayKey(Date())
        return data.to >= today && data.points.last.map { $0.day + data.bucketDays > today } ?? false
    }

    /// Only behind single days. Averages of weeks have the reach of their days around them, in the same colour.
    private var bandPoints: [UsualBand.Point] {
        guard data.bucketDays == 1 else { return [] }
        return usual.clipped(to: axis).filter { $0.day >= data.from && $0.day <= data.to }
    }

    private func moment(_ point: ChartPoint) -> Date { point.day.start().addingTimeInterval(Double(data.bucketDays) * 43_200) }

    private func usualArea(_ point: UsualBand.Point) -> some ChartContent {
        AreaMark(x: .value("Day", bandMoment(point.day)), yStart: .value("Low", point.low), yEnd: .value("High", point.high),
                 series: .value("Usual", "usual \(point.segment)"))
            .foregroundStyle(Palette.better.opacity(scheme == .dark ? 0.18 : 0.14))
            .interpolationMethod(.monotone)
            // One stop per day would stand between VoiceOver and the values.
            .accessibilityHidden(true)
    }

    /// Noon, like the points of single days. The first and the last day reach to the edges of the chart.
    private func bandMoment(_ day: DayKey) -> Date {
        day == data.from ? day.start() : day == data.to ? day.end() : day.start().addingTimeInterval(43_200)
    }

    /// The soft colour below the line. When a point stands for several days it shows how far those went instead.
    @ChartContentBuilder private func area(_ point: ChartPoint) -> some ChartContent {
        if data.bucketDays > 1 {
            AreaMark(x: .value("Day", moment(point)), yStart: .value("Low", max(point.low, axis.lowerBound)), yEnd: .value("High", min(point.high, axis.upperBound)),
                     series: .value("Reach", "reach \(point.segment)"))
                .foregroundStyle(ink.opacity(0.13))
                .interpolationMethod(.monotone)
                .accessibilityHidden(true)
        } else {
            let zero = metric.info.zero.map { min(max($0, axis.lowerBound), axis.upperBound) }
            AreaMark(x: .value("Day", moment(point)), yStart: .value("Base", zero ?? axis.lowerBound), yEnd: .value("Value", point.value),
                     series: .value("Fill", "fill \(point.segment)"))
                .foregroundStyle(zero == nil ? AnyShapeStyle(LinearGradient(colors: [ink.opacity(0.22), ink.opacity(0)], startPoint: .top, endPoint: .bottom))
                                 : AnyShapeStyle(ink.opacity(0.1)))
                .alignsMarkStylesWithPlotArea()
                .interpolationMethod(.monotone)
                .accessibilityHidden(true)
        }
    }

    private func zeroLine(_ value: Double) -> some ChartContent {
        RuleMark(y: .value("Zero", value))
            .foregroundStyle(Palette.label)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 3]))
            .accessibilityHidden(true)
    }

    private func line(_ point: ChartPoint) -> some ChartContent {
        LineMark(x: .value("Day", moment(point)), y: .value(metric.title, point.value), series: .value("Part", "line \(point.segment)"))
            .foregroundStyle(ink)
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)
            // The points say the same, one by one. Without them the line does.
            .accessibilityHidden(data.points.count <= 40)
            .accessibilityLabel(period(point))
            .accessibilityValue(metric.text(point.value))
    }

    /// Hollow inside the usual range, filled outside of it.
    private func dot(_ point: ChartPoint) -> some ChartContent {
        let isOutside = data.bucketDays == 1 && usual.range(on: point.day).map { !$0.contains(point.value) } ?? false
        return PointMark(x: .value("Day", moment(point)), y: .value(metric.title, point.value))
            .symbol {
                Circle().fill(ink).frame(width: 7, height: 7)
                    .overlay { if !isOutside { Circle().fill(Palette.card).frame(width: 3.6, height: 3.6) } }
            }
            .accessibilityLabel(period(point))
            .accessibilityValue(metric.text(point.value))
    }

    /// The day that is today, with the same dot as in the charts of a day.
    private func newest(_ point: ChartPoint) -> some ChartContent {
        PointMark(x: .value("Day", moment(point)), y: .value(metric.title, point.value))
            .symbol {
                ZStack {
                    Circle().fill(ink.opacity(0.22)).frame(width: 2 * ChartSize.halo)
                    Circle().fill(Palette.card).frame(width: 2 * ChartSize.ring)
                    Circle().fill(ink).frame(width: 2 * ChartSize.dot)
                }
            }
            .accessibilityHidden(true)
    }

    private func bar(_ point: ChartPoint, _ touched: ChartPoint?) -> some ChartContent {
        let isLoud = touched.map { $0.id == point.id } ?? (point.id == data.points.last?.id)
        let isOpen = touched == nil && goesOn(point)
        return BarMark(x: .value("Day", moment(point), unit: .day), y: .value(metric.title, point.value), width: .ratio(data.to - data.from < 10 ? 0.5 : 0.62))
            .foregroundStyle(ink.opacity(isOpen ? 0.35 : isLoud ? 1 : 0.6))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: barCorner, topTrailingRadius: barCorner, style: .continuous))
            .accessibilityLabel(period(point))
            .accessibilityValue(metric.text(point.value))
    }

    /// Four weeks have narrow bars: a larger corner would make points of them.
    private var barCorner: CGFloat { data.to - data.from < 10 ? ChartSize.bar : 3 }

    private func averageLine(_ value: Double) -> some ChartContent {
        RuleMark(y: .value("Average", value))
            .foregroundStyle(Palette.label)
            .lineStyle(StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [0.5, 4.5]))
            .accessibilityHidden(true)
    }

    /// "max 66" at the day it was. The point itself is in the line already.
    private func edge(_ extreme: ChartExtreme, _ sign: StatSign) -> some ChartContent {
        PointMark(x: .value("Day", extreme.day.start().addingTimeInterval(43_200)), y: .value("Value", extreme.value))
            .symbolSize(0)
            .annotation(position: sign == .highest ? .top : .bottom, spacing: 7,
                        overflowResolution: .init(x: .fit(to: .plot), y: .disabled)) {
                Text("\(sign.inline) \(metric.text(extreme.value, withUnit: false))")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.label)
                    .monospacedDigit()
                    .fixedSize()
                    .chartWord()
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .accessibilityHidden(true)
    }

    @ChartContentBuilder private func cursor(_ point: ChartPoint) -> some ChartContent {
        RuleMark(x: .value("Day", moment(point)))
            .foregroundStyle(Palette.text.opacity(0.55))
            .lineStyle(StrokeStyle(lineWidth: 1.5))
            .accessibilityHidden(true)
        PointMark(x: .value("Day", moment(point)), y: .value(metric.title, point.value))
            .symbol {
                Circle().fill(ink).frame(width: 2 * ChartSize.touched).padding(ChartSize.touchedRing - ChartSize.touched).background(Palette.card, in: .circle)
            }
            .accessibilityHidden(true)
    }

    // MARK: Axes

    /// The lines whose number has room beside the badge of the average.
    private var grid: some AxisContent {
        let near = shownAverage == nil ? 0 : 14 / height * (domain.upperBound - domain.lowerBound)
        return AxisMarks(position: .trailing, values: data.axis) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: ChartSize.grid)).foregroundStyle(Palette.hairline)
            if let number = value.as(Double.self), abs(number - (shownAverage ?? .infinity)) > near {
                AxisValueLabel { Text(data.axisText(number, metric: metric)).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }

    private func badge(_ average: Double) -> some AxisContent {
        // "7h 25m" would take a fifth of the chart. The number stands above it anyway.
        let text = metric.text(average, withUnit: false)
        return AxisMarks(position: .trailing, values: [average]) { _ in
            AxisValueLabel { AverageBadge(text: text.count <= 5 ? text : nil, tint: ink) }
        }
    }

    /// Below the middle of its day, where the point is.
    private var days: some AxisContent {
        AxisMarks(values: data.ticks.map { $0.start().addingTimeInterval(43_200) }) { value in
            AxisValueLabel(anchor: .top) {
                if let date = value.as(Date.self) {
                    Text(data.tickText(DayKey(date))).font(.caption2).foregroundStyle(Palette.axis)
                }
            }
        }
    }

    // MARK: VoiceOver

    /// The picture in one sentence, before VoiceOver goes through the single points.
    private var spoken: String {
        let name = tr("\(metric.title), history", "\(metric.title), Verlauf")
        let values = data.points.map(\.value)
        guard let low = values.min(), let high = values.max() else { return name + ". " + tr("No data in this time.", "Keine Daten in dieser Zeit.") }
        let days = tr("\(HeraFormat.day(data.from)) to \(HeraFormat.day(data.to))", "\(HeraFormat.day(data.from)) bis \(HeraFormat.day(data.to))")
        let range = tr("Between \(metric.text(low)) and \(metric.text(high))", "Zwischen \(metric.text(low)) und \(metric.text(high))")
        let average = data.average.map { tr(", average \(metric.text($0))", ", im Schnitt \(metric.text($0))") } ?? ""
        let points = data.bucketDays == 1 ? "" : " " + tr("Each point is the average of \(data.bucketDays) days.", "Jeder Punkt ist der Schnitt aus \(data.bucketDays) Tagen.")
        return name + ", " + days + ". " + range + average + "." + points
    }
}
