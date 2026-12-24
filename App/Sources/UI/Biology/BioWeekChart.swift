import SwiftUI
import Charts
import HeraCore

/// A value week by week, as it counted for the Biological Age. Colour and symbol say younger, typical or older, like the rows below
/// it. Touch it to read a week.
struct BioWeekChart: View {
    let row: BioRow
    let result: BioAgeResult

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var range = ChartRange.half
    @State private var touched: Date?

    /// Two weeks that follow each other. Each piece of the line has the colour of the week it leads to.
    private struct Piece: Identifiable {
        let from: BioWeekPoint
        let to: BioWeekPoint
        var id: Int { to.week.number }
    }

    var body: some View {
        let line = BioWeekLine(row, of: result, in: app.health.bioAge, range: range, gramsPerDrink: app.store.person.gramsPerDrink)
        VStack(alignment: .leading, spacing: Space.small) {
            header(line)
            chart(line)
            if line.points.count < 2 {
                NoteLine(symbol: "calendar", text: tr("The line grows by one point every Monday.", "Die Linie wächst jeden Montag um einen Punkt."))
            }
            Picker(tr("Time range", "Zeitraum"), selection: $range.animation(reduceMotion ? nil : .snappy)) {
                ForEach(BioWeekLine.ranges) { item in
                    Text(item.title).tag(item).accessibilityLabel(item.spokenTitle)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func selected(_ line: BioWeekLine) -> BioWeekPoint? {
        guard let touched else { return nil }
        let day = DayKey(touched)
        return line.points.min { abs($0.week + 3 - day) < abs($1.week + 3 - day) }
    }

    @ViewBuilder private func header(_ line: BioWeekLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            if let point = selected(line) {
                Text(line.amount.text(point.value)).fontWeight(.semibold).foregroundStyle(Palette.text)
                YearsText(years: point.years, font: .footnote.weight(.semibold))
                Spacer(minLength: Space.small)
                Text(tr("As of \(HeraFormat.day(point.week))", "Stand \(HeraFormat.day(point.week))")).foregroundStyle(Palette.label)
            } else {
                Text(tr("Week by week", "Woche für Woche")).foregroundStyle(Palette.label)
            }
        }
        .font(.footnote)
        .monospacedDigit()
        .frame(minHeight: 22)
    }

    // MARK: Chart

    private func chart(_ line: BioWeekLine) -> some View {
        let isCrowded = line.points.count > 30, signs = line.signs
        return Chart {
            if let typical = line.typical, row.item.id != .alcohol { typicalLine(typical) }
            ForEach(pieces(line)) { piece in connection(piece) }
            ForEach(line.points) { point in dot(point, size: isCrowded ? 5 : 8, hasSign: signs.contains(point.week)) }
            if let point = selected(line) { cursor(point) }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: line.from.start()...line.to.end())
        .chartYScale(domain: (line.axis.first ?? 0)...(line.axis.last ?? 1))
        .chartYAxis { yAxis(line) }
        .chartXAxis { xAxis }
        .chartXSelection(value: $touched)
        .sensoryFeedback(.selection, trigger: selected(line)?.id)
        .frame(height: 170)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("\(row.title), week by week", "\(row.title), Woche für Woche"))
        .accessibilityValue(line.summary)
    }

    private func pieces(_ line: BioWeekLine) -> [Piece] {
        zip(line.points, line.points.dropFirst()).filter { $0.segment == $1.segment }.map { Piece(from: $0, to: $1) }
    }

    private func moment(_ point: BioWeekPoint) -> Date { (point.week + 3).start() }

    private func connection(_ piece: Piece) -> some ChartContent {
        ForEach([piece.from, piece.to]) { point in
            LineMark(x: .value("Week", moment(point)), y: .value("Value", point.value), series: .value("Piece", piece.id))
        }
        .foregroundStyle(YearsText.fill(piece.to.years))
        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
    }

    private func dot(_ point: BioWeekPoint, size: CGFloat, hasSign: Bool) -> some ChartContent {
        PointMark(x: .value("Week", moment(point)), y: .value("Value", point.value))
            .symbol {
                if hasSign {
                    Image(systemName: Self.symbol(point.tone))
                        .font(.system(size: size, weight: .bold))
                        .foregroundStyle(YearsText.fill(point.years))
                } else {
                    // Hardly wider than the line, so a week between two gaps can still be seen.
                    Circle().fill(YearsText.fill(point.years)).frame(width: size / 2, height: size / 2)
                }
            }
    }

    private static func symbol(_ tone: MetricScale.Tone?) -> String {
        switch tone {
        case .good: "arrowtriangle.down.fill"
        case .low: "arrowtriangle.up.fill"
        default: "circle.fill"
        }
    }

    private func typicalLine(_ value: Double) -> some ChartContent {
        RuleMark(y: .value("Typical", value))
            .foregroundStyle(Palette.axis.opacity(0.7))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
            .annotation(position: .top, alignment: .leading, spacing: 2) {
                Text(tr("typical", "typisch")).font(.caption2).foregroundStyle(Palette.label).chartWord()
            }
    }

    private func cursor(_ point: BioWeekPoint) -> some ChartContent {
        RuleMark(x: .value("Week", moment(point)))
            .foregroundStyle(Palette.axis)
            .lineStyle(StrokeStyle(lineWidth: 1))
    }

    private func yAxis(_ line: BioWeekLine) -> some AxisContent {
        AxisMarks(position: .trailing, values: line.axis) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let number = value.as(Double.self) { Text(line.axisText(number)).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }

    private var xAxis: some AxisContent {
        let range = range
        return AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(axisLabel(DayKey(date), range)).font(.caption2).foregroundStyle(Palette.axis)
                }
            }
        }
    }
}

/// "14.9." for some months, "Sep" for a year.
private func axisLabel(_ day: DayKey, _ range: ChartRange) -> String {
    let month = String(HeraFormat.month(day.month).prefix(3))
    guard range != .year else { return month }
    return tr("\(day.dayOfMonth) \(month)", "\(day.dayOfMonth).\(day.month).")
}
