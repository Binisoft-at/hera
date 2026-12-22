import SwiftUI
import HeraCore

/// The row of ticks on a detail page. `color` gives each tick the colour of the zone its own value lies in.
struct TickGaugeView: View {
    let value: Double?
    let range: ClosedRange<Double>
    var color: (Double) -> Color
    /// The colour of the raised tick. nil: that of its place.
    var marker: Color?
    var gauge = HeraCore.TickGauge(ticks: 56)

    var body: some View {
        Canvas { context, size in
            let raised = value.flatMap { gauge.marker($0, range) }
            let pitch = size.width / CGFloat(gauge.ticks)
            let width = min(3.5, pitch * 0.62)
            for tick in 0..<gauge.ticks {
                let height = CGFloat(gauge.height(tick: tick, marker: raised))
                let x = CGFloat(tick) * pitch + (pitch - width) / 2
                let rect = CGRect(x: x, y: (size.height - height) / 2, width: width, height: height)
                let place = color(gauge.value(tick: tick, range))
                let shade = tick == raised ? marker ?? place : place.opacity(0.6)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(shade))
            }
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }
}

/// Energy as a row of little lights.
struct EnergyBarView: View {
    let percent: Double
    var ticks = 46

    var body: some View {
        Canvas { context, size in
            let lit = Geometry.litTicks(percent: percent, of: ticks)
            let pitch = size.width / CGFloat(ticks)
            let width = min(3.4, pitch * 0.6)
            let gradient = Gradient(colors: ScoreKind.energy.gradient)
            for tick in 0..<ticks {
                let rect = CGRect(x: CGFloat(tick) * pitch + (pitch - width) / 2, y: 0, width: width, height: size.height)
                let path = Path(roundedRect: rect, cornerRadius: width / 2)
                if tick < lit {
                    context.fill(path, with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
                } else {
                    context.fill(path, with: .color(Palette.track))
                }
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

/// Three-quarter dial with ticks and, if there is one, a band for the good range.
struct ArcDial<Center: View>: View {
    let value: Double?
    let range: ClosedRange<Double>
    var band: ClosedRange<Double>?
    let colors: [Color]
    var size: CGFloat = 92
    var ticks = 37
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            Canvas { context, canvas in
                let middle = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                let outer = min(canvas.width, canvas.height) / 2 - (band == nil ? 0 : 6)
                let reached = value.flatMap { Geometry.fraction($0, range.lowerBound, range.upperBound) } ?? -1
                for tick in 0..<ticks {
                    let share = Double(tick) / Double(ticks - 1)
                    let isLit = share <= reached + 0.0001
                    let path = line(at: 135 + share * 270, from: outer - 10, to: outer, around: middle)
                    let shade = isLit ? mix(share) : Palette.track
                    context.stroke(path, with: .color(shade), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                }
                if let band, let from = Geometry.dialAngle(band.lowerBound, range.lowerBound, range.upperBound),
                   let to = Geometry.dialAngle(band.upperBound, range.lowerBound, range.upperBound) {
                    var arc = Path()
                    arc.addArc(center: middle, radius: outer + 4.5, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
                    context.stroke(arc, with: .color(Palette.better), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                }
            }
            center
        }
        .frame(width: size, height: size)
    }

    private func mix(_ share: Double) -> Color { share < 0.5 ? colors.first ?? Palette.accent : colors.last ?? Palette.accent }

    private func line(at degrees: Double, from inner: CGFloat, to outer: CGFloat, around middle: CGPoint) -> Path {
        let angle = degrees * .pi / 180
        var path = Path()
        path.move(to: CGPoint(x: middle.x + cos(angle) * inner, y: middle.y + sin(angle) * inner))
        path.addLine(to: CGPoint(x: middle.x + cos(angle) * outer, y: middle.y + sin(angle) * outer))
        return path
    }
}

/// Half a dial below the big number. The middle is the calendar age; left is younger, right is older.
struct BioAgeDial: View {
    /// Biological age minus calendar age, in years.
    let delta: Double?
    /// Likely range around it, in years.
    var halfWidth: Double?

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width / 2, size.height) - 4
            let middle = CGPoint(x: size.width / 2, y: 0)
            for step in -95...95 where step % 2 == 0 || step % 10 == 0 {
                let years = Double(step) / 10
                let isMajor = step % 10 == 0
                let isLit = delta.map { $0 >= 0 ? (0...$0).contains(years) : ($0...0).contains(years) } ?? false
                let color = isLit ? ((delta ?? 0) < 0 ? Palette.better : Palette.worse) : Palette.track
                let length: CGFloat = isMajor ? 16 : 9
                context.stroke(line(years, radius - length, radius, middle), with: .color(color),
                               style: StrokeStyle(lineWidth: isMajor ? 2.4 : 1.4, lineCap: .round))
            }
            guard let delta else { return }
            if let halfWidth {
                var arc = Path()
                arc.addArc(center: middle, radius: radius - 24, startAngle: angle(delta + halfWidth), endAngle: angle(delta - halfWidth), clockwise: false)
                context.stroke(arc, with: .color(Palette.label.opacity(0.5)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            context.stroke(line(delta, radius - 26, radius + 2, middle), with: .color(Palette.text),
                           style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
        .frame(height: 150)
        .accessibilityHidden(true)
    }

    /// Older goes to the right: 90° is straight down, smaller angles are to the right.
    private func angle(_ years: Double) -> Angle { .degrees(90 - Geometry.bioAgeAngle(delta: years)) }

    private func line(_ years: Double, _ inner: CGFloat, _ outer: CGFloat, _ middle: CGPoint) -> Path {
        let radians = angle(years).radians
        var path = Path()
        path.move(to: CGPoint(x: middle.x + cos(radians) * inner, y: middle.y + sin(radians) * inner))
        path.addLine(to: CGPoint(x: middle.x + cos(radians) * outer, y: middle.y + sin(radians) * outer))
        return path
    }
}

/// Where today's value sits against the personal usual range. The range is always the middle third.
struct VitalRail: View {
    /// 0 = bottom, 1 = top.
    let position: Double?
    let tone: RangeTone

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            ZStack(alignment: .top) {
                Capsule().fill(Palette.raised)
                Rectangle().fill(Palette.better.opacity(0.4)).frame(height: height / 3).offset(y: height / 3)
                if let position {
                    Circle()
                        .strokeBorder(tone.color, lineWidth: 3)
                        .background(Circle().fill(Palette.card))
                        .frame(width: 13, height: 13)
                        .offset(y: (height - 13) * (1 - position))
                }
            }
            .clipShape(.capsule)
        }
        .frame(width: 19)
        .accessibilityHidden(true)
    }
}

/// Ten little blocks, for muscle freshness and adherence.
struct SegmentBar: View {
    /// 0…1
    let share: Double
    let tint: Color
    var segments = 10

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<segments, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Double(index) < (share * Double(segments)).rounded() ? tint : Palette.track)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
