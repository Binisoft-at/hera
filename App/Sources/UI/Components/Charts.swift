import SwiftUI
import Charts
import HeraCore

/// The chart on every detail page: one line, a dotted average, the usual range behind it. Touch it to read a day.
struct TrendChart: View {
    let metric: MetricID
    let data: ChartData
    /// The personal usual range, drawn as a soft band.
    var usual: ClosedRange<Double>?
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
                Text(caption(point)).font(.footnote).foregroundStyle(Palette.label)
            } else if let average = data.average {
                Text(tr("Average", "Schnitt")).font(.footnote).foregroundStyle(Palette.label)
                Text(metric.text(average)).font(.footnote.weight(.semibold)).foregroundStyle(Palette.body)
                if let before = data.previousAverage { change(average - before) }
            } else {
                Text(tr("No data in this time", "Keine Daten in dieser Zeit")).font(.footnote).foregroundStyle(Palette.label)
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit()
        .frame(height: 22)
    }

    private func change(_ difference: Double) -> some View {
        let decimals: Int = if case .number(let count) = metric.info.format { count } else { 0 }
        return Text(tr("\(HeraFormat.signed(difference, decimals: decimals)) vs before", "\(HeraFormat.signed(difference, decimals: decimals)) zu davor"))
            .font(.footnote)
            .foregroundStyle(Palette.label)
    }

    private func caption(_ point: ChartPoint) -> String {
        guard data.bucketDays > 1 else { return HeraFormat.day(point.day) }
        let end = min(point.day + (data.bucketDays - 1), data.to)
        return tr("\(HeraFormat.day(point.day)) – \(HeraFormat.day(end)), \(point.days) days with data",
                  "\(HeraFormat.day(point.day)) – \(HeraFormat.day(end)), \(point.days) Tage mit Daten")
    }

    private var chart: some View {
        Chart {
            if let usual { usualBand(usual) }
            ForEach(data.points) { point in line(point) }
            ForEach(data.points) { point in dot(point) }
            if let average = data.average { averageLine(average) }
            if let point = selected { cursor(point) }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: data.from.start()...data.to.end())
        .chartYScale(domain: (data.axis.first ?? 0)...(data.axis.last ?? 1))
        .chartYAxis { yAxis }
        .chartXAxis { xAxis }
        .chartXSelection(value: $touched)
        .sensoryFeedback(.selection, trigger: selected?.id)
        .frame(height: 230)
        .accessibilityLabel(tr("\(metric.title), history", "\(metric.title), Verlauf"))
    }

    private var lineStyle: LinearGradient { LinearGradient(colors: metric.gradient, startPoint: .leading, endPoint: .trailing) }

    private func moment(_ point: ChartPoint) -> Date { point.day.start().addingTimeInterval(Double(data.bucketDays) * 43_200) }

    private func usualBand(_ range: ClosedRange<Double>) -> some ChartContent {
        RectangleMark(yStart: .value("Low", range.lowerBound), yEnd: .value("High", range.upperBound))
            .foregroundStyle(Palette.better.opacity(0.10))
    }

    private func line(_ point: ChartPoint) -> some ChartContent {
        LineMark(x: .value("Day", moment(point)), y: .value(metric.title, point.value), series: .value("Part", point.segment))
            .foregroundStyle(lineStyle)
            .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)
    }

    private func dot(_ point: ChartPoint) -> some ChartContent {
        PointMark(x: .value("Day", moment(point)), y: .value(metric.title, point.value))
            .symbol {
                Circle()
                    .strokeBorder(metric.gradient.last ?? Palette.accent, lineWidth: 1.8)
                    .background(Circle().fill(Palette.card))
                    .frame(width: 7, height: 7)
                    .opacity(data.points.count > 40 ? 0 : 1)
            }
    }

    private func averageLine(_ value: Double) -> some ChartContent {
        RuleMark(y: .value("Average", value))
            .foregroundStyle(Palette.axis.opacity(0.7))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
    }

    private func cursor(_ point: ChartPoint) -> some ChartContent {
        RuleMark(x: .value("Day", moment(point)))
            .foregroundStyle(Palette.axis)
            .lineStyle(StrokeStyle(lineWidth: 1))
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .trailing, values: data.axis) { value in
            AxisGridLine().foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(metric.text(number, withUnit: false)).font(.caption2).foregroundStyle(Palette.axis)
                }
            }
        }
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(axisLabel(DayKey(date))).font(.caption2).foregroundStyle(Palette.axis)
                }
            }
        }
    }

    private func axisLabel(_ day: DayKey) -> String {
        if data.to - data.from < 10 { return HeraFormat.shortWeekday(day.weekday) }
        if data.to - data.from > 300 { return String(HeraFormat.month(day.month).prefix(3)) }
        return HeraLanguage.isGerman ? "\(day.dayOfMonth).\(day.month)." : "\(day.dayOfMonth) \(HeraFormat.month(day.month).prefix(3))"
    }
}

/// A small line without axes for lists, with the usual range behind it.
struct Sparkline: View {
    let values: [Double?]
    let colors: [Color]
    var usual: ClosedRange<Double>?

    var body: some View {
        Canvas { context, size in
            let known = values.compactMap { $0 } + [usual?.lowerBound, usual?.upperBound].compactMap { $0 }
            guard let low = known.min(), let high = known.max(), values.count > 1 else { return }
            let span = max(high - low, 0.0001)
            let inset: CGFloat = 4
            func y(_ value: Double) -> CGFloat { inset + (size.height - 2 * inset) * CGFloat(1 - (value - low) / span) }
            func x(_ index: Int) -> CGFloat { inset + (size.width - 2 * inset) * CGFloat(index) / CGFloat(values.count - 1) }
            if let usual {
                let rect = CGRect(x: 0, y: y(usual.upperBound), width: size.width, height: max(2, y(usual.lowerBound) - y(usual.upperBound)))
                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Palette.better.opacity(0.13)))
            }
            var path = Path()
            var isDrawing = false
            var last: CGPoint?
            for (index, value) in values.enumerated() {
                guard let value else { isDrawing = false; continue }
                let point = CGPoint(x: x(index), y: y(value))
                if isDrawing { path.addLine(to: point) } else { path.move(to: point) }
                isDrawing = true
                last = point
            }
            context.stroke(path, with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)),
                           style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            if let last {
                let dot = CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)
                context.fill(Path(ellipseIn: dot), with: .color(colors.last ?? Palette.accent))
            }
        }
        .frame(width: 88, height: 38)
        .accessibilityHidden(true)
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
        .chartXAxis { HourAxis() }
        .chartYAxis { PlainAxis() }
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
        .chartXAxis { HourAxis() }
        .chartYAxis { PlainAxis() }
        .frame(height: 170)
    }
}

/// The night as steps: awake on top, deep sleep at the bottom.
struct HypnogramChart: View {
    struct Part: Identifiable {
        let start: Date
        let end: Date
        let stage: SleepStageKind
        var id: Date { start }
    }

    let parts: [Part]

    static let order: [SleepStageKind] = [.awake, .rem, .core, .deep]

    static func color(_ stage: SleepStageKind) -> Color {
        switch stage {
        case .awake: ScoreKind.strain.gradient[0]
        case .rem: ScoreKind.stress.gradient[0]
        case .core, .unspecified: ScoreKind.sleep.gradient[0]
        case .deep: ScoreKind.sleep.gradient[1]
        case .inBed: Palette.track
        }
    }

    var body: some View {
        Chart(parts.filter { $0.stage != .inBed }) { part in
            BarMark(xStart: .value("From", part.start), xEnd: .value("To", part.end), y: .value("Stage", row(part.stage)), height: .fixed(22))
                .foregroundStyle(Self.color(part.stage))
                .cornerRadius(5)
        }
        .chartYScale(domain: Self.order.map(\.title))
        .chartXAxis { HourAxis() }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisValueLabel {
                    if let name = value.as(String.self) { Text(name).font(.caption2).foregroundStyle(Palette.axis) }
                }
            }
        }
        .frame(height: 150)
        .accessibilityLabel(tr("Sleep stages through the night", "Schlafphasen in der Nacht"))
    }

    private func row(_ stage: SleepStageKind) -> String { (stage == .unspecified ? SleepStageKind.core : stage).title }
}

private struct HourAxis: AxisContent {
    var body: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 5)) { value in
            AxisGridLine().foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(ClockTime(date).text).font(.caption2).foregroundStyle(Palette.axis)
                }
            }
        }
    }
}

private struct PlainAxis: AxisContent {
    var body: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine().foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(HeraFormat.number(number)).font(.caption2).foregroundStyle(Palette.axis)
                }
            }
        }
    }
}

/// Minutes in each heart rate zone as horizontal bars.
struct ZoneBars: View {
    /// Zones 0…5 in minutes.
    let minutes: [Double]
    let names: [String]

    var body: some View {
        let most = max(minutes.max() ?? 0, 1)
        VStack(spacing: 9) {
            ForEach(Array(minutes.enumerated().reversed()), id: \.offset) { index, value in
                HStack(spacing: Space.small) {
                    Text(index < names.count ? names[index] : "").font(.caption).foregroundStyle(Palette.label)
                        .frame(width: 112, alignment: .leading).lineLimit(1).minimumScaleFactor(0.8)
                    GeometryReader { proxy in
                        Capsule().fill(Palette.zones[min(index, Palette.zones.count - 1)])
                            .frame(width: max(4, proxy.size.width * value / most))
                    }
                    .frame(height: 9)
                    Text(HeraFormat.duration(minutes: value)).font(.caption.weight(.semibold)).foregroundStyle(Palette.body)
                        .monospacedDigit().frame(width: 56, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
