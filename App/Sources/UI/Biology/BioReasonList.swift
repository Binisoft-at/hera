import SwiftUI
import Charts
import HeraCore

/// Every value around the own age, from what makes younger to what makes older. A tap opens the reasons for it.
struct BioBalanceSection: View {
    let result: BioAgeResult

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened: BioRow?
    /// The page to go to once the sheet has closed.
    @State private var next: AppPlace?
    @State private var showsAll = false
    @State private var showsTypical = false

    /// More than this only repeats small bars.
    private static let short = 10

    var body: some View {
        // A button for one or two more would take as much room as they do.
        let all = result.movers(), isLong = all.count > Self.short + 2
        let rows = showsAll || !isLong ? all : result.movers(limit: Self.short), typical = result.typicalRows
        let widest = max(1, all.compactMap(\.years).map { abs($0) }.max() ?? 1)
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What makes you younger and older", "Was dich jünger und älter macht"),
                         detail: tr("Tap a value for the reasons.", "Tippe auf einen Wert für die Gründe."))
            HeraCard {
                VStack(alignment: .leading, spacing: 0) {
                    if all.isEmpty {
                        NoteLine(symbol: "equal.circle", text: tr("All your values are typical for your age.", "Alle deine Werte sind typisch für dein Alter."))
                            .padding(.bottom, Space.small)
                    } else {
                        BalanceHeader()
                        list(rows, widest: widest)
                        if isLong {
                            Button { change { showsAll.toggle() } } label: {
                                Text(showsAll ? tr("Show less", "Weniger zeigen") : tr("Show all \(all.count)", "Alle \(all.count) zeigen"))
                                    .font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
                                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if !typical.isEmpty {
                        Hairline().padding(.top, Space.small)
                        typicalHeader(typical.count)
                        if showsTypical { list(typical, widest: widest).transition(.opacity) }
                    }
                }
                // The last row is as high as a finger and brings its own air.
                .padding(.bottom, typical.isEmpty ? 0 : -Space.small)
            }
        }
        .sheet(item: $opened, onDismiss: {
            if let next { app.open(next) }
            next = nil
        }, content: { row in
            BioReasonSheet(row: row, result: result) { next = $0 }
        })
    }

    private func change(_ action: () -> Void) { withAnimation(reduceMotion ? nil : .snappy, action) }

    private func list(_ rows: [BioRow], widest: Double) -> some View {
        ForEach(rows) { row in
            Button { opened = row } label: { BalanceRow(title: row.title, years: row.years, widest: widest) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(tr("Shows the reasons", "Zeigt die Gründe"))
        }
    }

    private func typicalHeader(_ count: Int) -> some View {
        Button { change { showsTypical.toggle() } } label: {
            HStack(spacing: Space.small) {
                Text(count == 1 ? tr("1 more is typical for your age", "1 weiterer ist typisch für dein Alter")
                    : tr("\(count) more are typical for your age", "\(count) weitere sind typisch für dein Alter"))
                    .font(.subheadline).foregroundStyle(Palette.body).multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Palette.label)
                    .rotationEffect(.degrees(showsTypical ? 180 : 0))
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(showsTypical ? tr("open", "offen") : tr("closed", "geschlossen"))
    }
}

/// One value on its own: what it does to the age, and why.
private struct BioReasonSheet: View {
    let row: BioRow
    let result: BioAgeResult
    /// Called with a page before the sheet closes; the page below opens it.
    let open: (AppPlace) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HeraPage(spacing: Space.large) {
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.small) {
                        YearsText(years: row.years, font: .title2.weight(.semibold))
                        BioReasonDetail(row: row, result: result) { place in
                            open(place)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(row.title)
            .inlineNavigationTitle()
            .sheetTitleColour()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Schließen"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 480, minHeight: 560, idealHeight: 640)
        .sheetEdgeColour()
        #endif
    }
}

/// The curve from the studies with the person on it, why it weighs this much, and where that comes from.
struct BioReasonDetail: View {
    let row: BioRow
    let result: BioAgeResult
    /// On the page of the value itself, which already shows the number and needs no way to itself.
    var isOwnPage = false
    /// In a sheet, which has to close before the page of the value opens.
    var open: ((AppPlace) -> Void)?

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
                Button {
                    let place = row.place(in: result)
                    if let open { open(place) } else { app.open(place) }
                } label: {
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
            .foregroundStyle(YearsText.fill(row.years))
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
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let number = value.as(Double.self) { Text(HeraFormat.signed(number, decimals: decimals)).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }
}
