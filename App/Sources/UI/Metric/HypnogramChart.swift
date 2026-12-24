import SwiftUI
import HeraCore

/// The night as steps: awake on top, deep sleep at the bottom, each stage with how long it was. Hold a finger on it to read a stretch.
struct HypnogramChart: View {
    struct Part: Identifiable {
        let start: Date
        let end: Date
        let stage: SleepStageKind
        var id: Date { start }
    }

    let parts: [Part]
    /// Where the night was slept.
    var timeZone = TimeZone.current
    /// Minutes per stage. They come with the night, so they are the same numbers as in the rows below.
    var amounts: [SleepStageKind: Double] = [:]
    /// Above the chart, until a finger reads it.
    var facts: [Stat] = []

    @State private var finger: CGFloat?
    @State private var plotWidth: CGFloat = 0
    /// Where the lanes begin, right of the names.
    @State private var plotStart: CGFloat = 0
    /// A stage and its time need two lines, so the rows grow with the text.
    @ScaledMetric(relativeTo: .caption2) private var row: CGFloat = 34

    private static let bar: CGFloat = 24
    private static let space = "hypnogram"

    /// Every colour has at least 3 : 1 on a card, in light and in dark. Being awake is no kind of sleep and nothing bad: it stays grey.
    static func color(_ stage: SleepStageKind) -> Color {
        switch stage {
        case .awake: Palette.control
        case .rem: ScoreKind.stress.gradient[1]
        case .core, .unspecified: ScoreKind.sleep.gradient[0].mix(with: ScoreKind.sleep.ink, by: 0.4)
        case .deep: ScoreKind.sleep.gradient[1]
        case .inBed: Palette.track
        }
    }

    var body: some View {
        if let night = Night(parts) {
            let touched = finger.flatMap { x in plotWidth > 0 ? night.part(at: night.date(x / plotWidth)) : nil }
            VStack(alignment: .leading, spacing: Space.medium) {
                ChartHeader(x: touched == nil ? nil : finger.map { $0 + plotStart }, bubble: touched.map(bubble)) { StatStrip(stats: facts) }
                // The names take what they need and the night gets all the rest.
                HStack(alignment: .top, spacing: Space.medium) {
                    names(night).fixedSize()
                    canvas(night, touched)
                        .frame(height: row * CGFloat(night.stages.count) + ChartSize.hours)
                        .chartReveal()
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { (plotStart, plotWidth) = ($0.minX, $0.width) }
                        .chartScrub { finger = $0 }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(tr("Sleep stages through the night", "Schlafphasen in der Nacht"))
                        .accessibilityValue(spoken(night))
                }
            }
            .coordinateSpace(.named(Self.space))
            .sensoryFeedback(.selection, trigger: touched?.id) { _, new in new != nil }
        }
    }

    private func names(_ night: Night) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(night.stages, id: \.self) { stage in
                VStack(alignment: .leading, spacing: 0) {
                    Text(stage.title).foregroundStyle(Palette.label)
                    if let minutes = amounts[stage] {
                        Text(HeraFormat.duration(minutes: minutes)).fontWeight(.semibold).foregroundStyle(Palette.text).monospacedDigit()
                    }
                }
                .font(.caption2)
                .frame(height: row)
            }
        }
        .accessibilityHidden(true)
    }

    private func bubble(_ part: Part) -> ChartBubble {
        ChartBubble(value: part.stage.title, moment: HeraFormat.duration(minutes: part.end.timeIntervalSince(part.start) / 60), note: time(part.start) + "–" + time(part.end))
    }

    private func time(_ date: Date) -> String { ClockTime(date, timeZone: timeZone).text }

    /// "From 22:59 to 06:57. Awake 14m, REM 2h 3m, Core 3h 47m, Deep 1h 22m"
    private func spoken(_ night: Night) -> String {
        let stages = night.stages.compactMap { stage in amounts[stage].map { stage.title + " " + HeraFormat.duration(minutes: $0) } }
        let span = tr("From \(time(night.from)) to \(time(night.to))", "Von \(time(night.from)) bis \(time(night.to))")
        return [span, stages.joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: ". ")
    }

    // MARK: Drawing

    private func canvas(_ night: Night, _ touched: Part?) -> some View {
        Canvas { context, size in
            func x(_ date: Date) -> CGFloat { size.width * night.share(date) }
            func middle(_ stage: SleepStageKind) -> CGFloat { row * (CGFloat(night.row(stage)) + 0.5) }
            for stage in night.stages {
                let lane = CGRect(x: 0, y: middle(stage) - Self.bar / 2, width: size.width, height: Self.bar)
                context.fill(Path(roundedRect: lane, cornerRadius: 6), with: .color(Palette.track.opacity(0.3)))
            }
            // From one stage to the next: this makes one staircase out of loose blocks.
            for (part, next) in zip(night.parts, night.parts.dropFirst()) where night.row(part.stage) != night.row(next.stage) && next.start.timeIntervalSince(part.end) < 120 {
                let isDown = middle(next.stage) > middle(part.stage), reach = Self.bar / 2 - 3
                let from = middle(part.stage) + (isDown ? reach : -reach), to = middle(next.stage) + (isDown ? -reach : reach)
                var line = Path()
                line.move(to: CGPoint(x: x(next.start), y: from))
                line.addLine(to: CGPoint(x: x(next.start), y: to))
                let fade = Gradient(colors: [Self.color(part.stage), Self.color(next.stage)])
                context.stroke(line, with: .linearGradient(fade, startPoint: CGPoint(x: 0, y: from), endPoint: CGPoint(x: 0, y: to)), style: StrokeStyle(lineWidth: 1.5))
            }
            for part in night.parts {
                let start = x(part.start) + 0.5, width = max(3, x(part.end) - 0.5 - start)
                let block = CGRect(x: min(start, size.width - width), y: middle(part.stage) - Self.bar / 2, width: width, height: Self.bar)
                let isQuiet = touched.map { $0.id != part.id } ?? false
                context.fill(Path(roundedRect: block, cornerRadius: min(6, width / 2), style: .continuous), with: .color(Self.color(part.stage).opacity(isQuiet ? 0.45 : 1)))
            }
            clock(context, size, night)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// The real start and end at the edges, and the full hours that have room between them.
    private func clock(_ context: GraphicsContext, _ size: CGSize, _ night: Night) {
        func label(_ text: String) -> GraphicsContext.ResolvedText {
            context.resolve(Text(text).font(.caption2.monospacedDigit()).foregroundStyle(Palette.axis))
        }
        let first = label(time(night.from)), last = label(time(night.to)), room = CGSize(width: 80, height: 40)
        let left = first.measure(in: room).width + 8, right = size.width - last.measure(in: room).width - 8
        context.draw(first, at: CGPoint(x: 0, y: size.height), anchor: .bottomLeading)
        context.draw(last, at: CGPoint(x: size.width, y: size.height), anchor: .bottomTrailing)
        for hour in night.hours(timeZone) {
            let text = label(ClockTime(hour, timeZone: timeZone).axisText), x = size.width * night.share(hour), half = text.measure(in: room).width / 2
            if x - half > left, x + half < right { context.draw(text, at: CGPoint(x: x, y: size.height), anchor: .bottom) }
        }
    }
}

/// The parts of one night with their places.
private struct Night {
    let parts: [HypnogramChart.Part]
    let from: Date
    let to: Date
    /// Without stages there is only asleep and awake.
    let stages: [SleepStageKind]

    init?(_ parts: [HypnogramChart.Part]) {
        let shown = parts.filter { $0.stage != .inBed && $0.end > $0.start }.sorted { $0.start < $1.start }
        guard let from = shown.first?.start, let to = shown.map(\.end).max() else { return nil }
        (self.parts, self.from, self.to) = (shown, from, to)
        stages = shown.contains { $0.stage != .awake && $0.stage != .unspecified } ? [.awake, .rem, .core, .deep] : [.awake, .unspecified]
    }

    func row(_ stage: SleepStageKind) -> Int { stages.firstIndex(of: stage) ?? stages.firstIndex(of: .core) ?? 1 }
    func share(_ date: Date) -> CGFloat { CGFloat(date.timeIntervalSince(from) / max(to.timeIntervalSince(from), 1)) }
    func date(_ share: CGFloat) -> Date { from.addingTimeInterval(Double(min(max(share, 0), 1)) * to.timeIntervalSince(from)) }
    func part(at date: Date) -> HypnogramChart.Part? { parts.last { $0.start <= date && date <= $0.end } }

    /// Full hours, every second one in a normal night.
    func hours(_ timeZone: TimeZone) -> [Date] {
        let step = to.timeIntervalSince(from) > 5 * 3_600 ? 2 : 1
        let first = from.addingTimeInterval(Double((60 - ClockTime(from, timeZone: timeZone).minutes % 60) % 60) * 60)
        return stride(from: first, through: to, by: 3_600).filter { ClockTime($0, timeZone: timeZone).minutes / 60 % step == 0 }
    }
}
