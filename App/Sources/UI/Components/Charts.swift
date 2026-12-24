import SwiftUI
import Charts
import HeraCore

/// The chart on every detail page: one line, a dotted average, the usual range behind it. Touch it to read a day.
struct TrendChart: View {
    let metric: MetricID
    let data: ChartData
    /// What was usual at the time, drawn as a soft band that moves with the days.
    var usual = UsualBand()
    @State private var touched: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            header
            chart
        }
    }

    private var selected: ChartPoint? {
        guard let touched else { return nil }
        let day = DayKey(touched)
        return data.points.min { abs($0.day - day) < abs($1.day - day) }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            if let point = selected {
                Text(metric.text(point.value)).font(.headline).foregroundStyle(Palette.text)
                Text(caption(point)).font(.footnote).foregroundStyle(Palette.label).lineLimit(1).minimumScaleFactor(0.75)
            } else if let average = data.average {
                Text(tr("Average", "Schnitt")).font(.footnote).foregroundStyle(Palette.label)
                Text(metric.text(average)).font(.footnote.weight(.semibold)).foregroundStyle(Palette.body)
                if let before = data.previousAverage {
                    Text(MetricDelta.comparedWithBefore(average - before, metric).spoken).font(.footnote).foregroundStyle(Palette.label)
                }
            } else {
                Text(tr("No data in this time", "Keine Daten in dieser Zeit")).font(.footnote).foregroundStyle(Palette.label)
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit()
        .frame(minHeight: 22)
    }

    private func caption(_ point: ChartPoint) -> String {
        guard data.bucketDays > 1 else {
            guard let range = usual.range(on: point.day) else { return HeraFormat.day(point.day) }
            let low = metric.text(range.lowerBound, withUnit: false), high = metric.text(range.upperBound, withUnit: false)
            return tr("\(HeraFormat.day(point.day)), usual \(low) to \(high)", "\(HeraFormat.day(point.day)), üblich \(low) bis \(high)")
        }
        return tr("\(period(point)), \(point.days) days with data", "\(period(point)), \(point.days) Tage mit Daten")
    }

    /// "12 June", or "9 June – 15 June" when a point stands for more than one day.
    private func period(_ point: ChartPoint) -> String {
        guard data.bucketDays > 1 else { return HeraFormat.day(point.day) }
        return HeraFormat.day(point.day) + " – " + HeraFormat.day(min(point.day + (data.bucketDays - 1), data.to))
    }

    private var chart: some View {
        let band = bandPoints
        return Chart {
            ForEach(band) { point in usualArea(point) }
            if let zero = metric.info.zero, axis.contains(zero) { zeroLine(zero) }
            ForEach(data.points) { point in line(point) }
            ForEach(data.points) { point in dot(point) }
            if let average = data.average { averageLine(average) }
            if let point = selected { cursor(point) }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: data.from.start()...data.to.end())
        .chartYScale(domain: axis)
        .chartYAxis { yAxis }
        .chartXAxis { xAxis }
        .chartXSelection(value: $touched)
        .sensoryFeedback(.selection, trigger: selected?.id)
        .frame(height: 230)
        .accessibilityLabel(spoken)
    }

    /// The picture in one sentence, before VoiceOver goes through the single points.
    private var spoken: String {
        let name = tr("\(metric.title), history", "\(metric.title), Verlauf")
        let values = data.points.map(\.value)
        guard let low = values.min(), let high = values.max() else { return name + ". " + tr("No data in this time.", "Keine Daten in dieser Zeit.") }
        let days = tr("\(HeraFormat.day(data.from)) to \(HeraFormat.day(data.to))", "\(HeraFormat.day(data.from)) bis \(HeraFormat.day(data.to))")
        let range = tr("Between \(metric.text(low)) and \(metric.text(high))", "Zwischen \(metric.text(low)) und \(metric.text(high))")
        let average = data.average.map { tr(", average \(metric.text($0))", ", im Schnitt \(metric.text($0))") } ?? ""
        return name + ", " + days + ". " + range + average + "."
    }

    private var axis: ClosedRange<Double> { (data.axis.first ?? 0)...(data.axis.last ?? 1) }

    private var bandPoints: [UsualBand.Point] {
        usual.clipped(to: axis).filter { $0.day >= data.from && $0.day <= data.to }
    }

    /// One colour from the first day to the last: a line that gets paler towards the past would seem to say something about it, and its
    /// pale end is hard to see on a white card. A metric without a colour of its own is drawn like text, never in the colour for tapping.
    private var ink: Color { metric.scoreKind == nil && metric.info.group == .scores ? Palette.text : metric.tint }

    private func moment(_ point: ChartPoint) -> Date { point.day.start().addingTimeInterval(Double(data.bucketDays) * 43_200) }

    private func usualArea(_ point: UsualBand.Point) -> some ChartContent {
        AreaMark(x: .value("Day", bandMoment(point.day)), yStart: .value("Low", point.low), yEnd: .value("High", point.high),
                 series: .value("Usual", point.segment))
            .foregroundStyle(Palette.better.opacity(0.18))
            .interpolationMethod(.monotone)
            // One stop per day would stand between VoiceOver and the values.
            .accessibilityHidden(true)
    }

    /// Noon, like the points of single days. The first and the last day reach to the edges of the chart.
    private func bandMoment(_ day: DayKey) -> Date {
        day == data.from ? day.start() : day == data.to ? day.end() : day.start().addingTimeInterval(43_200)
    }

    private func zeroLine(_ value: Double) -> some ChartContent {
        RuleMark(y: .value("Zero", value))
            .foregroundStyle(Palette.label)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 3]))
            .accessibilityHidden(true)
    }

    private func line(_ point: ChartPoint) -> some ChartContent {
        LineMark(x: .value("Day", moment(point)), y: .value(metric.title, point.value), series: .value("Part", point.segment))
            .foregroundStyle(ink)
            .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)
            // The points say the same, one by one.
            .accessibilityHidden(true)
    }

    private func dot(_ point: ChartPoint) -> some ChartContent {
        PointMark(x: .value("Day", moment(point)), y: .value(metric.title, point.value))
            .symbol {
                Circle()
                    .strokeBorder(ink, lineWidth: 1.8)
                    .background(Circle().fill(Palette.card))
                    .frame(width: 7, height: 7)
                    .opacity(data.points.count > 40 ? 0 : 1)
            }
            .accessibilityLabel(period(point))
            .accessibilityValue(metric.text(point.value))
    }

    private func averageLine(_ value: Double) -> some ChartContent {
        RuleMark(y: .value("Average", value))
            .foregroundStyle(Palette.axis)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
            .accessibilityHidden(true)
    }

    private func cursor(_ point: ChartPoint) -> some ChartContent {
        RuleMark(x: .value("Day", moment(point)))
            .foregroundStyle(Palette.axis)
            .lineStyle(StrokeStyle(lineWidth: 1))
            .accessibilityHidden(true)
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .trailing, values: data.axis) { value in
            AxisGridLine().foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(data.axisText(number, metric: metric)).font(.caption2).foregroundStyle(Palette.axis)
                }
            }
        }
    }

    /// Below the middle of its day, where the point is.
    private var xAxis: some AxisContent {
        AxisMarks(values: data.ticks.map { $0.start().addingTimeInterval(43_200) }) { value in
            AxisValueLabel(anchor: .top) {
                if let date = value.as(Date.self) {
                    Text(data.tickText(DayKey(date))).font(.caption2).foregroundStyle(Palette.axis)
                }
            }
        }
    }
}

/// One value through a day, for example energy or strain so far.
struct DayCurve: View {
    struct Point: Identifiable {
        let date: Date
        let value: Double
        var isForecast = false
        var id: Date { date }
    }

    let points: [Point]
    let colors: [Color]
    let domain: ClosedRange<Date>
    var range: ClosedRange<Double> = 0...100

    var body: some View {
        Chart(points) { point in
            AreaMark(x: .value("Time", point.date), yStart: .value("Base", range.lowerBound), yEnd: .value("Value", point.value),
                     series: .value("Part", point.isForecast ? 1 : 0))
                .foregroundStyle(LinearGradient(colors: [(colors.last ?? Palette.accent).opacity(point.isForecast ? 0.08 : 0.25), .clear],
                                                startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
            LineMark(x: .value("Time", point.date), y: .value("Value", point.value), series: .value("Part", point.isForecast ? 1 : 0))
                .foregroundStyle(colors.last ?? Palette.accent)
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: point.isForecast ? [3, 5] : []))
                .interpolationMethod(.monotone)
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: range)
        .chartXAxis { hourAxis(domain) }
        .chartYAxis { plainAxis }
        .frame(height: 170)
    }
}

/// Bars through a day, for example stress every 15 minutes. A missing bar means "not measured", not "zero".
struct DayBars: View {
    struct Bar: Identifiable {
        let start: Date
        let minutes: Double
        let value: Double
        let color: Color
        var id: Date { start }
    }

    let bars: [Bar]
    let domain: ClosedRange<Date>
    var range: ClosedRange<Double> = 0...100

    var body: some View {
        Chart(bars) { bar in
            RectangleMark(xStart: .value("From", bar.start.addingTimeInterval(60)),
                          xEnd: .value("To", bar.start.addingTimeInterval(bar.minutes * 60 - 60)),
                          yStart: .value("Base", range.lowerBound), yEnd: .value("Value", max(bar.value, range.lowerBound + 2)))
                .foregroundStyle(bar.color)
                .cornerRadius(2)
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: range)
        .chartXAxis { hourAxis(domain) }
        .chartYAxis { plainAxis }
        .frame(height: 170)
    }
}

/// The hours people think in: midnight, six, noon, six. Every third or every hour when the time is shorter. None right at the end,
/// where its label would run into the numbers of the other axis.
private func clockHours(_ domain: ClosedRange<Date>) -> [Date] {
    let calendar = Calendar.current, seconds = domain.upperBound.timeIntervalSince(domain.lowerBound)
    guard seconds > 0, let first = calendar.dateInterval(of: .hour, for: domain.lowerBound)?.start else { return [] }
    let step = seconds > 16 * 3_600 ? 6 : seconds > 6 * 3_600 ? 3 : 1
    return stride(from: first, through: domain.upperBound.addingTimeInterval(-seconds / 10), by: 3_600)
        .filter { $0 >= domain.lowerBound && calendar.component(.hour, from: $0) % step == 0 }
}

@MainActor @AxisContentBuilder private func hourAxis(_ domain: ClosedRange<Date>) -> some AxisContent {
    AxisMarks(values: clockHours(domain)) { value in
        AxisGridLine().foregroundStyle(Palette.hairline)
        AxisValueLabel {
            if let date = value.as(Date.self) {
                Text(ClockTime(date).text).font(.caption2).foregroundStyle(Palette.axis).fixedSize()
            }
        }
    }
}

@MainActor @AxisContentBuilder private var plainAxis: some AxisContent {
    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
        AxisGridLine().foregroundStyle(Palette.hairline)
        AxisValueLabel {
            if let number = value.as(Double.self) {
                Text(HeraFormat.number(number)).font(.caption2).foregroundStyle(Palette.axis)
            }
        }
    }
}

extension HeartZone {
    /// "2 · Moderate" in lists. Texts speak of "zone 2", so the number belongs to the name.
    var rowTitle: String { "\(rawValue) · \(title)" }
}

/// Minutes in each heart rate zone as horizontal bars.
struct ZoneBars: View {
    /// Zones 0…5 in minutes.
    let minutes: [Double]
    let names: [String]

    @Environment(\.dynamicTypeSize) private var typeSize
    /// Both columns grow with the text. With very large text the bar gets a line of its own.
    @ScaledMetric(relativeTo: .caption) private var nameWidth: CGFloat = 112
    @ScaledMetric(relativeTo: .caption) private var amountWidth: CGFloat = 56

    var body: some View {
        let most = max(minutes.max() ?? 0, 1)
        VStack(spacing: Space.small) {
            ForEach(Array(minutes.enumerated().reversed()), id: \.offset) { index, value in
                Group {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: Space.small) {
                                name(index)
                                Spacer(minLength: 0)
                                amount(value)
                            }
                            bar(index, value, most)
                        }
                    } else {
                        HStack(spacing: Space.small) {
                            name(index).frame(width: nameWidth, alignment: .leading)
                            bar(index, value, most)
                            amount(value).frame(width: amountWidth, alignment: .trailing)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func name(_ index: Int) -> some View {
        Text(index < names.count ? names[index] : "").font(.caption).foregroundStyle(Palette.label).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func amount(_ value: Double) -> some View {
        Text(HeraFormat.duration(minutes: value)).font(.caption.weight(.semibold)).foregroundStyle(Palette.body).monospacedDigit().lineLimit(1)
    }

    private func bar(_ index: Int, _ value: Double, _ most: Double) -> some View {
        GeometryReader { proxy in
            // A zone without a single minute has no bar.
            if value >= 0.5 {
                Capsule().fill(Palette.zones[min(index, Palette.zones.count - 1)])
                    .frame(width: max(4, proxy.size.width * value / most))
            }
        }
        .frame(height: 9)
    }
}
