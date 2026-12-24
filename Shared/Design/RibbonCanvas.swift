import SwiftUI
import HeraCore

/// The drawing of a day, for the app and the watch.
struct RibbonCanvas: View, Equatable {
    enum Style { case full, compact, watch }

    let ribbon: DayRibbon
    var style: Style = .full
    /// Today's target zone, only for strain.
    var target: ClosedRange<Double>?
    /// While the finger reads a value, the dot of now is gone.
    var dimmed = false

    /// Where a moment and a value stand. The lane above, the line and the finger all ask here, so they can't disagree.
    struct Place {
        let ribbon: DayRibbon
        /// The part between the first and the last moment, from the highest to the lowest value.
        let plot: CGRect

        init(_ ribbon: DayRibbon, size: CGSize, style: Style) {
            self.ribbon = ribbon
            let isFull = style == .full
            // The end of a round line and the halo of now need room at the edges.
            let left: CGFloat = 1.5, top: CGFloat = isFull ? 7 : 3, right = isFull ? ChartSize.axisColumn : 5, bottom = isFull ? ChartSize.hours : 3
            plot = CGRect(x: left, y: top, width: max(1, size.width - left - right), height: max(1, size.height - top - bottom))
        }

        func x(_ date: Date) -> CGFloat {
            let from = ribbon.domain.lowerBound, whole = ribbon.domain.upperBound.timeIntervalSince(from)
            return plot.minX + plot.width * min(1, max(0, date.timeIntervalSince(from) / whole))
        }

        func y(_ value: Double) -> CGFloat {
            let scale = ribbon.scale
            return plot.maxY - plot.height * min(1, max(0, (value - scale.lowerBound) / (scale.upperBound - scale.lowerBound)))
        }

        func point(_ point: DayRibbon.Point) -> CGPoint { CGPoint(x: x(point.date), y: y(point.value)) }

        func date(at x: CGFloat) -> Date {
            let whole = ribbon.domain.upperBound.timeIntervalSince(ribbon.domain.lowerBound)
            return ribbon.domain.lowerBound.addingTimeInterval(whole * min(1, max(0, (x - plot.minX) / plot.width)))
        }
    }

    var body: some View {
        Canvas { context, size in
            let place = Place(ribbon, size: size, style: style)
            grid(context, place, size)
            if let target {
                let top = place.y(target.upperBound), band = CGRect(x: place.plot.minX, y: top, width: place.plot.width, height: place.y(target.lowerBound) - top)
                context.fill(Path(roundedRect: band, cornerRadius: 4), with: .color(ChartInk.move.opacity(0.1)))
            }
            for phase in ribbon.phases { column(context, place, phase) }
            pieces(context, place)
            if style == .full { coffee(context, place) }
            if let now = ribbon.now, !dimmed { dot(context, at: place.point(now)) }
        }
        // The numbers of an axis have no room to grow without end. Header and chips do.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityHidden(true)
    }

    private var width: CGFloat { style == .full ? ChartSize.line : ChartSize.thinLine }

    // MARK: Behind the line

    private func grid(_ context: GraphicsContext, _ place: Place, _ size: CGSize) {
        let plot = place.plot, strong = context.environment.colorSchemeContrast == .increased
        for value in style == .full ? ribbon.lines : Array(ribbon.lines.prefix(1)) {
            let y = place.y(value)
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: plot.maxX, y: y)) },
                           with: .color(strong ? Palette.axis : Palette.hairline), lineWidth: ChartSize.grid)
            guard style == .full else { continue }
            context.draw(axis(HeraFormat.number(value)), at: CGPoint(x: size.width, y: y), anchor: .trailing)
        }
        guard style == .full else { return }
        for date in hours(isWide: size.width >= ChartSize.wide) {
            let x = place.x(date)
            guard date >= ribbon.domain.lowerBound, x <= plot.maxX - 12 else { continue }
            // The first hour of a chart that begins with it stands inside.
            let isFirst = x < plot.minX + 8
            context.draw(axis(ClockTime(date, timeZone: ribbon.timeZone).axisText), at: CGPoint(x: isFirst ? 0 : x, y: size.height), anchor: isFirst ? .bottomLeading : .bottom)
        }
    }

    private func axis(_ text: String) -> Text { Text(text).font(.caption2.monospacedDigit()).foregroundStyle(Palette.axis) }

    /// The hours people think in: midnight, six, noon, six.
    private func hours(isWide: Bool) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ribbon.timeZone
        guard let first = calendar.dateInterval(of: .hour, for: ribbon.domain.lowerBound)?.start else { return [] }
        let step = isWide ? 3 : 6
        return stride(from: first, through: ribbon.domain.upperBound, by: 3_600).filter { calendar.component(.hour, from: $0) % step == 0 }
    }

    /// Joins the symbol above with its stretch of the line.
    private func column(_ context: GraphicsContext, _ place: Place, _ phase: DayRibbon.Phase) {
        let from = place.x(phase.from), to = place.x(phase.to), wide = max(6, to - from), top: CGFloat = style == .full ? 2 : 0
        let rect = CGRect(x: (from + to - wide) / 2, y: top, width: wide, height: place.plot.maxY - top)
        let environment = context.environment
        let strength = (environment.colorScheme == .dark ? 0.1 : 0.07) * (environment.colorSchemeContrast == .increased ? 2 : 1) * (phase.isPlanned ? 0.6 : 1)
        context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(ChartInk.phase(phase.kind).opacity(strength)))
    }

    private func coffee(_ context: GraphicsContext, _ place: Place) {
        for mark in ribbon.marks {
            let cup = Text(Image(systemName: "cup.and.saucer.fill")).font(.system(size: 9)).foregroundStyle(Palette.label)
            context.draw(cup, at: CGPoint(x: place.x(mark.date), y: place.plot.maxY - 3), anchor: .bottom)
        }
    }

    // MARK: The line

    /// First every area, then every line: so no area lies on the line beside it.
    private func pieces(_ context: GraphicsContext, _ place: Place) {
        let known = ribbon.pieces.filter { !$0.isForecast && !$0.points.isEmpty }
        let lines = known.map { $0.points.map(place.point) }
        let ends = RibbonSeam.trim(zip(known, lines).map { RibbonSeam.Piece(from: $1[0].x, to: $1[$1.count - 1].x, isPhase: $0.phase != nil) },
                                   gap: width + ChartSize.air, least: 2)
        let drawn = zip(lines, ends).map { points, range in range.map { points.count > 1 ? Geometry.cut(points, from: $0.lowerBound, to: $0.upperBound) : points } ?? [] }
        for (piece, points) in zip(known, drawn) where points.count > 1 {
            area(context, place, path(points), points, color(piece), charges(piece) ? 0.3 : 0.13)
        }
        forecast(context, place)
        for (piece, points) in zip(known, drawn) {
            guard points.count > 1 else {
                if let point = points.first { context.fill(circle(point, 0.9 * width), with: .color(color(piece))) }
                continue
            }
            stroke(context, place, piece, path(points), points)
        }
    }

    private func charges(_ piece: DayRibbon.Piece) -> Bool { piece.phase.map { [.sleep, .nap, .mindful].contains($0.kind) } ?? false }
    private func color(_ piece: DayRibbon.Piece) -> Color { piece.phase.map { ChartInk.phase($0.kind) } ?? ChartInk.base(ribbon.topic) }

    /// The curves of Energy and caffeine are smooth as they are.
    private func path(_ points: [CGPoint]) -> Path {
        Path { path in
            guard ribbon.topic != .energy, ribbon.topic != .caffeine else { return path.addLines(points) }
            path.move(to: points[0])
            for step in Geometry.smooth(points) { path.addCurve(to: step.end, control1: step.first, control2: step.second) }
        }
    }

    private func area(_ context: GraphicsContext, _ place: Place, _ line: Path, _ points: [CGPoint], _ color: Color, _ strength: Double) {
        guard let first = points.first, let last = points.last else { return }
        var shape = line
        shape.addLine(to: CGPoint(x: last.x, y: place.plot.maxY))
        shape.addLine(to: CGPoint(x: first.x, y: place.plot.maxY))
        shape.closeSubpath()
        context.fill(shape, with: .linearGradient(Gradient(colors: [color.opacity(strength), color.opacity(0)]),
                                                  startPoint: CGPoint(x: 0, y: place.plot.minY), endPoint: CGPoint(x: 0, y: place.plot.maxY)))
    }

    private func stroke(_ context: GraphicsContext, _ place: Place, _ piece: DayRibbon.Piece, _ line: Path, _ points: [CGPoint]) {
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        var shading = GraphicsContext.Shading.color(color(piece))
        if ribbon.topic == .stress, piece.phase == nil {
            // Higher is also darker, so the height isn't the only sign.
            let low = ChartInk.stress.mix(with: Palette.card, by: 0.25), high = ChartInk.stress.mix(with: Palette.text, by: 0.35)
            shading = .linearGradient(Gradient(colors: [high, low]), startPoint: CGPoint(x: 0, y: place.y(100)), endPoint: CGPoint(x: 0, y: place.y(0)))
        }
        // What was only estimated is paler, without a gap.
        let guessed = Path { path in
            for (a, b) in zip(piece.points, piece.points.dropFirst()) where a.isEstimated && b.isEstimated {
                let from = a == piece.points.first ? place.x(a.date) - width : place.x(a.date), to = b == piece.points.last ? place.x(b.date) + width : place.x(b.date)
                path.addRect(CGRect(x: from, y: 0, width: to - from, height: place.plot.maxY + width))
            }
        }
        guard !guessed.isEmpty else { return context.stroke(line, with: shading, style: style) }
        var known = context, pale = context
        known.clip(to: guessed, options: .inverse)
        known.stroke(line, with: shading, style: style)
        pale.clip(to: guessed)
        pale.opacity = 0.45
        pale.stroke(line, with: shading, style: style)
    }

    /// Known is solid, guessed is dotted.
    private func forecast(_ context: GraphicsContext, _ place: Place) {
        for piece in ribbon.pieces where piece.isForecast {
            guard let first = piece.points.first, let last = piece.points.last else { continue }
            let points = Geometry.cut(piece.points.map(place.point), from: place.x(first.date) + 7, to: place.x(last.date))
            guard points.count > 1 else { continue }
            let color = ChartInk.base(ribbon.topic)
            area(context, place, path(points), points, color, 0.07)
            context.stroke(path(points), with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: ChartSize.thinLine, lineCap: .round, lineJoin: .round, dash: [1.5, 5.5]))
        }
    }

    private func dot(_ context: GraphicsContext, at point: CGPoint) {
        let color = ChartInk.now(ribbon.topic), size: CGFloat = style == .full ? 1 : 0.8
        context.fill(circle(point, size * ChartSize.halo), with: .color(color.opacity(0.22)))
        context.fill(circle(point, size * ChartSize.ring), with: .color(Palette.card))
        context.fill(circle(point, size * ChartSize.dot), with: .color(color))
    }

    private func circle(_ middle: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius))
    }
}

/// What happened, as symbols above the line: each over its stretch, as long as it took. VoiceOver reads the chart and the chips instead.
struct RibbonLaneBar: View {
    let ribbon: DayRibbon
    var style: RibbonCanvas.Style = .full
    /// The phase under the finger. The others step back while it reads.
    var touched: String?
    var isReading = false
    /// What a tap on a phase does, nil for nothing.
    var action: (DayRibbon.Phase) -> (() -> Void)? = { _ in nil }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var height: CGFloat {
        switch style {
        case .full: ChartSize.lane
        case .compact: ChartSize.laneCompact
        case .watch: ChartSize.laneWatch
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let place = RibbonCanvas.Place(ribbon, size: CGSize(width: proxy.size.width, height: 100), style: style)
            let items = ribbon.phases.map { RibbonLane.Item(start: place.x($0.from), width: place.x($0.to) - place.x($0.from), weight: $0.weight) }
            let slots = RibbonLane.place(items, in: place.plot.maxX, minimum: height + (style == .compact ? 2 : 0), gap: style == .full ? 3 : 2)
            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(ribbon.phases, slots)), id: \.0.id) { phase, slot in
                    if let slot { sign(phase, width: slot.upperBound - slot.lowerBound).offset(x: slot.lowerBound) }
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func sign(_ phase: DayRibbon.Phase, width: CGFloat) -> some View {
        if let action = action(phase) {
            Button(action: action) { capsule(phase, width: width).frame(height: 44).contentShape(.rect) }
                .buttonStyle(.plain)
                .offset(y: (height - 44) / 2)
        } else {
            capsule(phase, width: width)
        }
    }

    private func capsule(_ phase: DayRibbon.Phase, width: CGFloat) -> some View {
        let color = ChartInk.phase(phase.kind), isTouched = isReading && touched == phase.id
        let strength = min(1, (scheme == .dark ? 0.24 : 0.15) * (contrast == .increased ? 2 : 1) * (phase.isPlanned ? 0.6 : 1))
        return ViewThatFits(in: .horizontal) {
            if style == .full {
                HStack(spacing: 4) {
                    symbol(phase, isTouched)
                    Text(ribbon.number(phase)).font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(isTouched ? Palette.card : Palette.text)
                }
                .padding(.horizontal, 5)
                .fixedSize()
            }
            symbol(phase, isTouched)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(width: width, height: height)
        .background(isTouched ? color : color.opacity(strength), in: .capsule)
        .opacity(isReading && !isTouched ? 0.5 : 1)
    }

    private func symbol(_ phase: DayRibbon.Phase, _ isTouched: Bool) -> some View {
        Image(systemName: phase.symbol)
            .font(.system(size: style == .full ? 11 : 8, weight: .semibold))
            .foregroundStyle(isTouched ? Palette.card : ChartInk.symbol(phase.kind))
    }
}
