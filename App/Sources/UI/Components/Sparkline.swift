import SwiftUI
import HeraCore

/// A small line without axes for lists, with the usual range behind it. Its last point is the newest value.
struct Sparkline: View {
    let values: [Double?]
    let colors: [Color]
    var usual: ClosedRange<Double>?
    /// A thin dashed line, for example at zero where a value can be plus or minus.
    var reference: Double?
    var size = CGSize(width: 88, height: 38)
    /// The last value belongs to a day that still goes on. The line ends the day before, so it doesn't fall down every morning, and only the
    /// dot stands for today.
    var isRunning = false

    /// Room for the halo of the last point.
    private static let inset: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            let marks: [Double?] = [usual?.lowerBound, usual?.upperBound, reference]
            let known: [Double] = (values + marks).compactMap { $0 }
            guard let low = known.min(), let high = known.max(), values.count > 1 else { return }
            let inset = Self.inset, span = max(high - low, 0.0001), ink = colors.last ?? Palette.accent
            // When all days are the same the line runs through the middle, not along the floor.
            func y(_ value: Double) -> CGFloat { high == low ? size.height / 2 : inset + (size.height - 2 * inset) * CGFloat(1 - (value - low) / span) }
            func x(_ index: Int) -> CGFloat { inset + (size.width - 2 * inset) * CGFloat(index) / CGFloat(values.count - 1) }
            if let usual {
                let rect = CGRect(x: 0, y: y(usual.upperBound), width: size.width, height: max(2, y(usual.lowerBound) - y(usual.upperBound)))
                context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(Palette.better.opacity(0.14)))
            }
            if let reference {
                var zero = Path()
                zero.move(to: CGPoint(x: 0, y: y(reference)))
                zero.addLine(to: CGPoint(x: size.width, y: y(reference)))
                context.stroke(zero, with: .color(Palette.axis.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            let stretches = stretches.map { $0.map { CGPoint(x: x($0.index), y: y($0.value)) } }
            // One fade from the highest point to the floor, so two stretches of a line don't look like two lines.
            let fade = GraphicsContext.Shading.linearGradient(Gradient(colors: [ink.opacity(0.16), ink.opacity(0)]),
                                                              startPoint: CGPoint(x: 0, y: inset), endPoint: CGPoint(x: 0, y: size.height))
            let stroke = GraphicsContext.Shading.linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
            var drawn = stretches
            if isRunning, (values.last ?? nil) != nil, !drawn.isEmpty { drawn[drawn.count - 1].removeLast() }
            for points in drawn {
                guard let first = points.first, let last = points.last else { continue }
                guard points.count > 1 else {
                    // A day between two gaps is no line, but it was measured.
                    context.fill(circle(first, 1.4), with: stroke)
                    continue
                }
                var line = Path()
                line.move(to: first)
                for step in Geometry.smooth(points) { line.addCurve(to: step.end, control1: step.first, control2: step.second) }
                if reference == nil {
                    var area = line
                    area.addLine(to: CGPoint(x: last.x, y: size.height))
                    area.addLine(to: CGPoint(x: first.x, y: size.height))
                    context.fill(area, with: fade)
                }
                context.stroke(line, with: stroke, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let last = stretches.last?.last {
                context.fill(circle(last, 5.5), with: .color(ink.opacity(0.25)))
                context.fill(circle(last, 4.2), with: .color(Palette.card))
                context.fill(circle(last, 3), with: .color(ink))
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    /// Values without a gap between them.
    private var stretches: [[(index: Int, value: Double)]] {
        var result: [[(index: Int, value: Double)]] = [], isOpen = false
        for (index, value) in values.enumerated() {
            guard let value else { isOpen = false; continue }
            if isOpen { result[result.count - 1].append((index, value)) } else { result.append([(index, value)]) }
            isOpen = true
        }
        return result
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }
}
