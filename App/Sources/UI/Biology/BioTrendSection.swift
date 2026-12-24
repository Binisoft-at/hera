import SwiftUI
import Charts
import HeraCore

/// Where the number came from and where the habits are heading: the history next to the own age, and the pace below it.
struct BioTrendSection: View {
    let result: BioAgeResult

    @Environment(AppModel.self) private var app
    @State private var range = ChartRange.half

    /// One value a week, so shorter ranges would show a single dot.
    private static let ranges: [ChartRange] = [.quarter, .half, .year, .all]

    var body: some View {
        let trend = BioTrend.make(app.health.bioAge, range: range, end: app.day)
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("History", "Verlauf"))
            HeraCard(padding: 0) {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ChipRow(items: Self.ranges, selection: $range, title: { $0.title }).padding(.top, Space.small)
                    BioTrendChart(trend: trend).padding(.horizontal, Space.large)
                    Hairline().padding(.horizontal, Space.large)
                    BioPaceScale(pace: result.pace, weeks: app.health.bioAge.weeks(until: result)).padding(.horizontal, Space.large)
                }
                .padding(.bottom, Space.large)
            }
        }
    }
}

struct BioTrendChart: View {
    let trend: BioTrend

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var touched: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            header
            chart
            if trend.points.count < 2 {
                NoteLine(symbol: "calendar", text: tr("A new point every Monday.", "Jeden Montag kommt ein Punkt dazu."))
            }
        }
    }

    // MARK: Header

    private var selected: BioTrend.Point? { touched.flatMap { trend.nearest(to: DayKey($0)) } }

    private var header: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
        return layout {
            if let point = selected {
                Text("≈ \(Int(point.age.rounded(.toNearestOrEven)))").font(.headline).foregroundStyle(Palette.text)
                Text(readout(point)).font(.footnote).foregroundStyle(Palette.label)
            } else if let change = trend.change, let first = trend.points.first {
                if YearsText.symbol(change) == nil {
                    Text("=").font(.headline).foregroundStyle(Palette.body).accessibilityLabel(tr("unchanged", "unverändert"))
                } else {
                    YearsText(years: change, font: .headline)
                }
                Text(tr("since \(HeraFormat.day(first.week))", "seit \(HeraFormat.day(first.week))")).font(.footnote).foregroundStyle(Palette.label)
            }
        }
        .monospacedDigit()
        .lineLimit(isLarge ? 2 : 1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
    }

    private func readout(_ point: BioTrend.Point) -> String {
        let gap = point.age - point.own, years = Int(abs(gap).rounded())
        let side = years == 0 ? tr("like your age", "wie dein Alter") : gap < 0 ? tr("\(years) younger", "\(years) jünger") : tr("\(years) older", "\(years) älter")
        let reasons = trend.events.first { $0.day == point.week }?.reasons.map(\.title) ?? []
        return ([side, HeraFormat.day(point.week)] + reasons).joined(separator: " · ")
    }

    // MARK: Chart

    private var chart: some View {
        Chart {
            ForEach(trend.stretches) { stretch in area(stretch) }
            own
            ForEach(trend.events) { event in mark(event) }
            ForEach(trend.stretches) { stretch in line(stretch) }
            if let last = trend.points.last { knob(last) }
            if let point = selected { cursor(point) }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: trend.from.start()...trend.to.end())
        .chartYScale(domain: (trend.axis.first ?? 0)...(trend.axis.last ?? 1))
        .chartYAxis { yAxis }
        .chartXAxis { xAxis }
        .chartXSelection(value: $touched)
        .sensoryFeedback(.selection, trigger: selected?.id)
        .padding(.top, trend.events.isEmpty ? 0 : 24)
        .frame(height: 230)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Biological Age, history", "Biologisches Alter, Verlauf"))
        .accessibilityValue(spoken)
    }

    private func moment(_ day: Double) -> Date {
        let whole = day.rounded(.down)
        return DayKey(number: Int(whole)).start().addingTimeInterval((day - whole) * 86_400)
    }

    private func colour(_ stretch: BioTrend.Stretch) -> Color { stretch.isYounger ? Palette.betterFill : Palette.worseFill }

    private func area(_ stretch: BioTrend.Stretch) -> some ChartContent {
        ForEach(Array(stretch.corners.enumerated()), id: \.offset) { _, corner in
            AreaMark(x: .value("Day", moment(corner.day)), yStart: .value("Own age", corner.own), yEnd: .value("Biological Age", corner.age),
                     series: .value("Stretch", "area \(stretch.id)"))
                .foregroundStyle(colour(stretch).opacity(0.18))
        }
    }

    private func line(_ stretch: BioTrend.Stretch) -> some ChartContent {
        ForEach(Array(stretch.corners.enumerated()), id: \.offset) { _, corner in
            LineMark(x: .value("Day", moment(corner.day)), y: .value("Biological Age", corner.age), series: .value("Stretch", "line \(stretch.id)"))
                .foregroundStyle(colour(stretch))
                .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
        }
    }

    private var own: some ChartContent {
        ForEach(Array(trend.ownLine.enumerated()), id: \.offset) { index, corner in
            LineMark(x: .value("Day", moment(corner.day)), y: .value("Own age", corner.own), series: .value("Stretch", "own"))
                .foregroundStyle(Palette.axis)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.5, 5]))
            if index == 0 {
                PointMark(x: .value("Day", moment(corner.day)), y: .value("Own age", corner.own))
                    .symbolSize(0)
                    .annotation(position: isYounger ? .topTrailing : .bottomTrailing, spacing: 3) {
                        Text(tr("Your age", "Dein Alter")).font(.caption2.weight(.medium)).foregroundStyle(Palette.label).chartWord()
                    }
            }
        }
    }

    /// The name of the own age stands on the side where the other line isn't.
    private var isYounger: Bool { trend.points.first.map { $0.age < $0.own } ?? true }

    private func mark(_ event: BioTrend.Event) -> some ChartContent {
        RuleMark(x: .value("Day", event.day.start()))
            .foregroundStyle(Palette.hairline)
            .lineStyle(StrokeStyle(lineWidth: 1))
            // Also the symbol of the first or last week stays inside the card.
            .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                Image(systemName: event.reasons.first?.symbol ?? "circle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.label)
                    .frame(width: 20, height: 20)
                    .background(Palette.raised, in: .circle)
            }
    }

    /// The newest number, with the same dot and halo as in the other charts.
    private func knob(_ point: BioTrend.Point) -> some ChartContent {
        let colour = YearsText.fill(point.age - point.own)
        return PointMark(x: .value("Day", point.week.start()), y: .value("Biological Age", point.age))
            .symbol {
                Circle().fill(colour).frame(width: 9, height: 9)
                    .padding(2).background(Palette.card, in: .circle)
                    .padding(4).background(colour.opacity(0.25), in: .circle)
            }
    }

    private func cursor(_ point: BioTrend.Point) -> some ChartContent {
        RuleMark(x: .value("Day", point.week.start())).foregroundStyle(Palette.axis).lineStyle(StrokeStyle(lineWidth: 1))
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .trailing, values: trend.axis) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let number = value.as(Double.self) { Text(HeraFormat.number(number)).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }

    private var xAxis: some AxisContent {
        let scale = trend.scale
        return AxisMarks(values: scale.ticks.map { $0.start().addingTimeInterval(43_200) }) { value in
            AxisValueLabel(anchor: .top) {
                if let date = value.as(Date.self) { Text(scale.tickText(DayKey(date))).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }

    private var spoken: String {
        guard let first = trend.points.first, let last = trend.points.last else { return tr("No number yet", "Noch keine Zahl") }
        func text(_ point: BioTrend.Point) -> String { "\(HeraFormat.day(point.week)): \(Int(point.age.rounded(.toNearestOrEven)))" }
        guard trend.points.count > 1 else { return text(last) }
        return [text(first), text(last), trend.change.map { BioTexts.years($0) }].compactMap { $0 }.joined(separator: ", ")
    }
}

/// How fast the habits move against the calendar. The mark in the middle is the calendar itself.
struct BioPaceScale: View {
    let pace: BioPace?
    /// Weeks with a number so far.
    let weeks: Int

    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack(alignment: .firstTextBaseline) {
                Button { withAnimation(reduceMotion ? nil : .snappy) { isOpen.toggle() } } label: {
                    HStack(spacing: 5) {
                        Text(tr("Pace of ageing", "Tempo des Alterns"))
                        Image(systemName: isOpen ? "info.circle.fill" : "info.circle")
                    }
                    .font(.subheadline).foregroundStyle(Palette.label)
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, -10)
                .accessibilityHint(tr("Explains the pace", "Erklärt das Tempo"))
                Spacer(minLength: Space.small)
                ShortText(pace.map(BioTexts.pace) ?? "\(min(weeks, BioPace.minimumWeeks))/\(BioPace.minimumWeeks)")
                    .font(.headline).foregroundStyle(Palette.text).monospacedDigit()
            }
            if let pace { scale(pace) } else { waiting }
            if isOpen { NoteLine(symbol: "info.circle", text: BioTexts.paceInfo).transition(.opacity) }
        }
    }

    private func scale(_ pace: BioPace) -> some View {
        let place = CGFloat(Geometry.fraction(pace.shown, -1, 3) ?? 0.5)
        let colour = pace.fill
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                let width = proxy.size.width, x = place * width, middle = width / 2
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.track).frame(height: 8)
                    Rectangle().fill(colour).frame(width: abs(x - middle), height: 8).offset(x: min(x, middle))
                    Capsule().fill(Palette.text).frame(width: 3, height: 18).offset(x: middle - 1.5)
                    Circle().strokeBorder(colour, lineWidth: 4).frame(width: 18, height: 18).padding(2).background(Palette.card, in: .circle)
                        .offset(x: min(max(x - 11, -2), width - 20))
                }
                .frame(height: 22)
            }
            .frame(height: 22)
            ZStack {
                HStack { Text("−1×"); Spacer(); Text("3×") }
                Text("1×")
            }
            .font(.caption2).foregroundStyle(Palette.axis).monospacedDigit()
            Text(BioTexts.paceMeaning(pace)).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: Double(min(weeks, BioPace.minimumWeeks)), total: Double(BioPace.minimumWeeks)).tint(Palette.info)
            Text(tr("After \(BioPace.minimumWeeks) weeks you see here where your habits are heading.", "Nach \(BioPace.minimumWeeks) Wochen siehst du hier, wohin deine Gewohnheiten gehen."))
                .font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
