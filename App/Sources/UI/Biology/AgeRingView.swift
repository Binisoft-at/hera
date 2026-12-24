import SwiftUI
import HeraCore

/// The Biological Age in the middle of a ring that starts at the own age: back in time (counter-clockwise) is younger, onwards is older.
/// The colour gets paler across the likely range. Speaks through the view around it.
struct AgeRingView: View {
    enum Size {
        /// On the page and at the end of the questionnaire, on the card of the Biology tab, on the shared picture.
        case page, card, picture

        var diameter: CGFloat {
            switch self {
            case .page: 236
            case .card: 148
            case .picture: 250
            }
        }

        var line: CGFloat { self == .card ? 12 : 16 }
        var number: CGFloat { self == .card ? 50 : 78 }
    }

    let ring: AgeRing?
    let number: Int?
    /// Above the mark at twelve o'clock: "Your age 36.6". Not on the small card.
    var ownAge: String?
    var size = Size.page

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1
    @State private var isDrawn = false

    var body: some View {
        VStack(spacing: 6) {
            if let ownAge {
                Text(ownAge).font(size == .picture ? .system(size: 15, weight: .semibold) : .footnote.weight(.semibold)).foregroundStyle(Palette.body)
                    .lineLimit(1).minimumScaleFactor(size == .picture ? 1 : 0.7)
            }
            HStack(spacing: 6) {
                if size != .card { side("−", alignment: .trailing) }
                ZStack {
                    RingPicture(ring: ring, line: size.line, diameter: size.diameter, progress: isDrawn || size == .picture || reduceMotion ? 1 : 0)
                    middle
                }
                .frame(width: size.diameter, height: size.diameter)
                if size != .card { side("+", alignment: .leading) }
            }
        }
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: Motion.celebration)) { isDrawn = true } }
        .animation(reduceMotion ? nil : .snappy, value: ring)
        .accessibilityHidden(true)
    }

    /// How many years a quarter of the ring is.
    private func side(_ sign: String, alignment: Alignment) -> some View {
        Text(ring.map { sign + "\($0.sideYears)" } ?? "")
            .font(.system(size: 11)).foregroundStyle(Palette.axis).monospacedDigit()
            .frame(width: 24, alignment: alignment)
    }

    private var middle: some View {
        let points = size.number * (size == .picture ? 1 : min(scale, 1.15))
        return VStack(spacing: -4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("≈").font(.system(size: points * 0.42, weight: .semibold, design: .rounded)).foregroundStyle(Palette.label)
                Text(number.map { "\($0)" } ?? "–")
                    .font(.system(size: points, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            if size != .card {
                Text(tr("years", "Jahre")).font(size == .picture ? .system(size: 15) : .footnote).foregroundStyle(Palette.label)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: size.diameter - 2 * size.line - 24)
    }
}

/// Everything drawn, from nothing (0) to the whole ring (1), so the arc and its knob always move together.
private struct RingPicture: View, Animatable {
    let ring: AgeRing?
    let line: CGFloat
    let diameter: CGFloat
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private var radius: CGFloat { (diameter - line) / 2 }

    var body: some View {
        ZStack {
            Circle().strokeBorder(Palette.track, lineWidth: line)
            if let ring {
                ForEach(ring.freeYears, id: \.self) { year in dot(year, ring) }
                ForEach(ring.bands) { band in arc(band, ring) }
                // The own age.
                Capsule().fill(Palette.text).frame(width: 3, height: line + 7).offset(y: -radius - 1.5)
                knob(ring)
            }
        }
    }

    private func dot(_ year: Int, _ ring: AgeRing) -> some View {
        let size: CGFloat = year % ring.sideYears == 0 ? 3.6 : 2.2
        return Circle().fill(Palette.axis.opacity(0.6)).frame(width: size, height: size)
            .offset(y: -radius).rotationEffect(.degrees(ring.degrees(Double(year))))
    }

    private func arc(_ band: AgeRing.Band, _ ring: AgeRing) -> some View {
        let start = ring.degrees(band.start) * progress, end = ring.degrees(band.end) * progress
        let colour = band.isYounger ? Palette.betterFill : Palette.worseFill
        let strong = colour.opacity(band.startStrength), pale = colour.opacity(band.endStrength)
        // The gradient runs clockwise, a younger band is counted the other way round.
        let colours = end < start ? [pale, strong] : [strong, pale]
        // Two bands that only touch leave a thin line of light between them. The end in full colour reaches a little under its neighbour,
        // or under the mark of the own age.
        let joint = band.startStrength == 1 ? 0.6 * progress : 0
        return RingArc(from: min(start, end) - (end < start ? 0 : joint), to: max(start, end) + (end < start ? joint : 0), line: line)
            .stroke(AngularGradient(colors: colours, center: .center, startAngle: .degrees(min(start, end) - 90), endAngle: .degrees(max(start, end) - 90)),
                    style: StrokeStyle(lineWidth: line, lineCap: .butt))
    }

    private func knob(_ ring: AgeRing) -> some View {
        Circle().strokeBorder(YearsText.fill(ring.value), lineWidth: 4.5).frame(width: line + 6, height: line + 6)
            .padding(2)
            .background(Palette.card, in: .circle)
            .offset(y: -radius)
            .rotationEffect(.degrees(ring.degrees(ring.value) * progress))
    }
}

/// Degrees clockwise from twelve o'clock.
private struct RingArc: Shape {
    let from: Double
    let to: Double
    let line: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: (min(rect.width, rect.height) - line) / 2,
                    startAngle: .degrees(from - 90), endAngle: .degrees(to - 90), clockwise: false)
        return path
    }
}

/// The same ring while there is no number: how much is there already, or a symbol for the reason.
struct WaitingRing: View {
    /// 0…1. nil where nothing fills up.
    var share: Double?
    var value: String?
    var caption: String?
    var symbol: String?

    private let diameter: CGFloat = 190
    private let line: CGFloat = 14
    /// So long that the last stroke doesn't meet the first one.
    private var dash: [CGFloat] {
        let length = (diameter - line) * .pi
        return [3, length / (length / 9).rounded() - 3]
    }

    var body: some View {
        ZStack {
            Circle().inset(by: line / 2).stroke(Palette.track, style: StrokeStyle(lineWidth: line, dash: dash))
            if let share {
                RingArc(from: 0, to: 360 * min(max(share, 0), 1), line: line).stroke(Palette.info, style: StrokeStyle(lineWidth: line, lineCap: .round))
            }
            VStack(spacing: 0) {
                if let symbol { Image(systemName: symbol).font(.system(size: 44, weight: .light)).foregroundStyle(Palette.label) }
                if let value { Text(value).font(.system(size: 42, weight: .semibold, design: .rounded)).foregroundStyle(Palette.text).monospacedDigit() }
                if let caption { Text(caption).font(.footnote).foregroundStyle(Palette.label) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: diameter - 2 * line - 24)
        }
        .frame(width: diameter, height: diameter)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
