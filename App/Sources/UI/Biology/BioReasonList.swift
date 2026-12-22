import SwiftUI
import Charts
import HeraCore

/// Every value with the years it stands for, the strongest first. A row opens to its curve and the reasons for its weight.
struct BioReasonList: View {
    let result: BioAgeResult

    @State private var open: String?
    @State private var showsAll = false

    private static let short = 6

    var body: some View {
        let rows = result.contributors
        let widest = max(1, rows.compactMap(\.years).map { abs($0) }.max() ?? 1)
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Why this number", "Warum diese Zahl"),
                         detail: tr("Your age plus these years. Tap a value for the reasons.", "Dein Alter plus diese Jahre. Tippe auf einen Wert, dann siehst du die Gründe."))
            HeraCard {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(showsAll ? rows : Array(rows.prefix(Self.short))) { row in
                        if row.id != rows.first?.id { Hairline().padding(.vertical, 6) }
                        BioReasonRow(row: row, result: result, widest: widest, isOpen: isOpen(row))
                    }
                    if rows.count > Self.short { more(rows.count) }
                    Hairline().padding(.vertical, Space.small)
                    total
                }
            }
        }
        .sensoryFeedback(.selection, trigger: open)
    }

    private func isOpen(_ row: BioRow) -> Binding<Bool> {
        Binding { open == row.id } set: { open = $0 ? row.id : nil }
    }

    private func more(_ count: Int) -> some View {
        Button { withAnimation(.snappy) { showsAll.toggle() } } label: {
            Text(showsAll ? tr("Show less", "Weniger zeigen") : tr("Show all \(count)", "Alle \(count) zeigen"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var total: some View {
        HStack {
            Text(tr("Together", "Zusammen")).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
            Spacer()
            YearsText(years: result.delta)
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }
}

private struct BioReasonRow: View {
    let row: BioRow
    let result: BioAgeResult
    let widest: Double
    @Binding var isOpen: Bool

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Button { withAnimation(reduceMotion ? nil : .snappy) { isOpen.toggle() } } label: { header }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityValue(isOpen ? tr("open", "offen") : tr("closed", "geschlossen"))
            if isOpen { BioReasonDetail(row: row, result: result).transition(.opacity) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                Text(row.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                if !typeSize.isAccessibilitySize { YearsText(years: row.years) }
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Palette.label).rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            if typeSize.isAccessibilitySize { YearsText(years: row.years) }
            YearsBar(years: row.years ?? 0, widest: widest)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

/// A bar from the middle: to the left younger, to the right older.
private struct YearsBar: View {
    let years: Double
    let widest: Double

    var body: some View {
        GeometryReader { proxy in
            let half = proxy.size.width / 2
            let length = max(2, half * CGFloat(min(1, abs(years) / max(widest, 0.01))))
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.raised)
                Capsule().fill(YearsText.color(years)).frame(width: length).offset(x: years < 0 ? half - length : half)
                Rectangle().fill(Palette.axis).frame(width: 1).offset(x: half)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// The curve from the studies with the person on it, why it weighs this much, and where that comes from.
struct BioReasonDetail: View {
    let row: BioRow
    let result: BioAgeResult
    /// On the page of the value itself, which already shows the number and needs no way to itself.
    var isOwnPage = false

    @Environment(AppModel.self) private var app
    @State private var detail: BioRowDetail?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            Text(row.item.id.about).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            if !isOwnPage { values }
            if let detail {
                if detail.curve.count > 2 { BioCurveChart(row: row, detail: detail, gramsPerDrink: gramsPerDrink) }
                weight(BioTexts.weightReasons(detail))
                sources(detail.sources)
            }
            if !isOwnPage {
                Button { app.open(row.place(in: result)) } label: {
                    Label(tr("Open this value", "Diesen Wert öffnen"), systemImage: "arrow.up.right").font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.accent)
            }
        }
        .padding(.vertical, Space.small)
        .task(id: app.health.key(result)) { detail = BioAgeEngine.detail(of: row, in: result) }
    }

    private var gramsPerDrink: Double { app.store.person.gramsPerDrink }

    private var values: some View {
        VStack(alignment: .leading, spacing: 0) {
            ValueRow(title: tr("You", "Du"), value: row.value == nil ? tr("No value yet", "Noch kein Wert") : row.text(gramsPerDrink: gramsPerDrink),
                     note: result.window(of: row))
            if let typical = row.typicalText, let peers = result.peers(of: row) { ValueRow(title: peers.title, value: typical) }
        }
    }

    @ViewBuilder private func weight(_ reasons: [String]) -> some View {
        if !reasons.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Why it counts this much", "Warum es so viel zählt")).font(.footnote.weight(.semibold)).foregroundStyle(Palette.body)
                    .accessibilityAddTraits(.isHeader)
                ForEach(reasons, id: \.self) { reason in
                    Text(reason).font(.footnote).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private func sources(_ sources: [BioSource]) -> some View {
        if !sources.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(GuideHeading.sources.title).font(.footnote.weight(.semibold)).foregroundStyle(Palette.body).accessibilityAddTraits(.isHeader)
                ForEach(sources) { source in
                    if let url = source.url {
                        Link(destination: url) {
                            Label(source.title, systemImage: "arrow.up.right.square")
                                .foregroundStyle(Palette.accent)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(.rect)
                        }
                    } else {
                        Text(source.title).foregroundStyle(Palette.label).padding(.vertical, 4)
                    }
                }
            }
            .font(.footnote)
        }
    }
}

/// Value on the x axis, years on the y axis. The dot is the person.
private struct BioCurveChart: View {
    let row: BioRow
    let detail: BioRowDetail
    let gramsPerDrink: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Years older or younger", "Jahre älter oder jünger")).font(.caption).foregroundStyle(Palette.label)
            Chart {
                RuleMark(y: .value("Typical", 0)).foregroundStyle(Palette.axis.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
                ForEach(Array(detail.curve.enumerated()), id: \.offset) { _, point in line(point) }
                if let marker = detail.marker { dot(marker) }
            }
            .chartLegend(.hidden)
            .chartXScale(domain: domain)
            .chartXAxis { xAxis }
            .chartYAxis { yAxis }
            .frame(height: 150)
            Text(row.gaugeUnit).font(.caption).foregroundStyle(Palette.label)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Curve: years older or younger. \(row.gaugeUnit)", "Kurve: Jahre älter oder jünger. \(row.gaugeUnit)"))
        .accessibilityValue(row.text(gramsPerDrink: gramsPerDrink) + ", " + BioTexts.years(row.years))
    }

    private var domain: ClosedRange<Double> {
        let low = detail.curve.first?.x ?? 0, high = detail.curve.last?.x ?? 1
        return low...max(high, low + 0.001)
    }

    private func line(_ point: BioCurvePoint) -> some ChartContent {
        LineMark(x: .value("Value", point.x), y: .value("Years", point.years))
            .foregroundStyle(Palette.info)
            .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)
    }

    private func dot(_ point: BioCurvePoint) -> some ChartContent {
        PointMark(x: .value("Value", point.x), y: .value("Years", point.years))
            .symbolSize(110)
            .foregroundStyle(YearsText.color(row.years))
            // Inside the chart also at its edge, and readable where the curve runs behind it.
            .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                Text(tr("You", "Du")).font(.caption2.weight(.semibold)).foregroundStyle(Palette.text)
                    .padding(.horizontal, 3)
                    .background(Palette.card.opacity(0.85), in: .capsule)
            }
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisValueLabel {
                if let number = value.as(Double.self) { Text(row.gaugeText(number, gramsPerDrink: gramsPerDrink)).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }

    /// Four lines over four years or more stand on whole years.
    private var decimals: Int {
        let years = detail.curve.map(\.years) + [0]
        return (years.max() ?? 0) - (years.min() ?? 0) >= 4 ? 0 : 1
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine().foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let number = value.as(Double.self) { Text(HeraFormat.signed(number, decimals: decimals)).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }
}
