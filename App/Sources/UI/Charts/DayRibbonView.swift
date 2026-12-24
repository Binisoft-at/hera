import SwiftUI
import HeraCore

/// A day as a line with its phases, to read with the finger.
struct DayRibbonView: View {
    let ribbon: DayRibbon
    let facts: [Stat]
    var target: ClosedRange<Double>?
    /// `AppModel.workoutName` by workout.
    var names: [UUID: String] = [:]
    /// Formats the value.
    let unit: MetricID
    /// A finger that stands still, only for pictures.
    var previewFinger: Date?

    /// Only this view is drawn again while the finger moves, not the panel around it.
    @State private var finger: CGFloat?
    @State private var width: CGFloat = 0
    @Environment(AppModel.self) private var app
    @Environment(\.openMetric) private var openMetric

    private struct Reading {
        let x: CGFloat
        let y: CGFloat?
        let phase: DayRibbon.Phase?
        let bubble: ChartBubble
    }

    private var plot: CGFloat { width >= ChartSize.wide ? ChartSize.plotWide : ChartSize.plot }
    private var place: RibbonCanvas.Place {
        RibbonCanvas.Place(ribbon, size: CGSize(width: width, height: 7 + plot + ChartSize.hours), style: .full)
    }

    var body: some View {
        let reading = reading
        VStack(alignment: .leading, spacing: 0) {
            ChartHeader(x: reading?.x, bubble: reading?.bubble) {
                StatStrip(stats: facts, nowTint: ChartInk.now(ribbon.topic))
            }
            .padding(.bottom, Space.small)
            RibbonLaneBar(ribbon: ribbon, touched: reading?.phase?.id, isReading: reading != nil) { open($0) }
                .chartFollows()
                // The lane lies on the plot: its touch areas reach into it.
                .zIndex(1)
            RibbonCanvas(ribbon: ribbon, target: target, dimmed: reading != nil)
                .equatable()
                .chartReveal()
                .frame(height: 7 + plot + ChartSize.hours)
                .overlay {
                    if let reading { FingerMark(x: reading.x, y: reading.y, tint: tint(reading.phase), top: 2, bottom: place.plot.maxY) }
                }
                .chartScrub { finger = $0 }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("\(ribbon.title) through the day", "\(ribbon.title) durch den Tag"))
                .accessibilityValue(facts.map(\.spoken).joined(separator: ". "))
                .accessibilityChartDescriptor(RibbonDescriptor(ribbon: ribbon, unit: unit))
            if ribbon.phases.contains(where: { !$0.isPlanned }) {
                PhaseChips(ribbon: ribbon, names: names) { open($0) }.padding(.top, Space.medium)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sensoryFeedback(.selection, trigger: reading?.phase?.id) { _, new in new != nil }
        .accessibilityElement(children: .contain)
    }

    private func tint(_ phase: DayRibbon.Phase?) -> Color { phase.map { ChartInk.phase($0.kind) } ?? ChartInk.now(ribbon.topic) }

    /// The page of the phase. The one that is open already leads nowhere.
    private func open(_ phase: DayRibbon.Phase) -> (() -> Void)? {
        if let workout = phase.workout { return { app.open(.workout(workout)) } }
        guard let metric = phase.metric, metric != openMetric else { return nil }
        return { app.open(.metric(metric)) }
    }

    // MARK: The finger

    private var reading: Reading? {
        guard width > 0, let date = finger.map(place.date(at:)) ?? previewFinger else { return nil }
        guard let read = ribbon.reading(at: date) else {
            // Movement is a gap in Stress. The gap has a name all the same.
            let phase = ribbon.phase(at: date)
            return Reading(x: place.x(date), y: nil, phase: phase,
                           bubble: ChartBubble(value: "–", moment: ClockTime(date, timeZone: ribbon.timeZone).text, symbol: phase?.symbol,
                                               tint: phase.map { ChartInk.symbol($0.kind) } ?? Palette.label, note: gap(phase, at: date)))
        }
        let point = read.point, time = ribbon.time(of: point).text
        let bubble = read.isForecast && point != ribbon.now
            ? ChartBubble(value: "≈ " + unit.text(point.value), moment: time, note: ribbon.topic == .energy ? tr("if it stays quiet", "wenn es ruhig bleibt") : nil)
            : ChartBubble(value: unit.text(point.value), moment: time, symbol: read.phase?.symbol, tint: read.phase.map { ChartInk.symbol($0.kind) } ?? Palette.label,
                          note: note(read))
        return Reading(x: place.x(point.date), y: place.y(point.value), phase: read.phase, bubble: bubble)
    }

    private func name(_ phase: DayRibbon.Phase) -> String { phase.workout.flatMap { names[$0] } ?? phase.title }

    private func note(_ reading: DayRibbon.Reading) -> String? {
        if let phase = reading.phase { return name(phase) + "\u{00A0} " + ribbon.number(phase) }
        return [.energy, .stress].contains(ribbon.topic) ? LevelBand(reading.point.value).title : nil
    }

    private func gap(_ phase: DayRibbon.Phase?, at date: Date) -> String? {
        guard let phase else { return ribbon.now.map { date > $0.date } ?? false ? nil : StressBin.Kind.noData.title }
        guard ribbon.topic == .stress, phase.kind == .workout else { return name(phase) }
        return name(phase) + " · " + tr("moving", "in Bewegung")
    }
}

/// The day on a card of Home: the symbols and the line, nothing to touch.
struct DayRibbonStrip: View {
    let ribbon: DayRibbon

    var body: some View {
        VStack(spacing: 4) {
            RibbonLaneBar(ribbon: ribbon, style: .compact).chartFollows()
            RibbonCanvas(ribbon: ribbon, style: .compact).equatable().chartReveal().frame(height: ChartSize.plotCompact)
        }
        .accessibilityHidden(true)
    }
}
