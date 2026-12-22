import SwiftUI
import HeraCore

/// A small line without axes for lists, with the usual range behind it.
struct Sparkline: View {
    let values: [Double?]
    let colors: [Color]
    var usual: ClosedRange<Double>?
    /// A thin dashed line, for example at zero where a value can be plus or minus.
    var reference: Double?
    var size = CGSize(width: 88, height: 38)

    var body: some View {
        Canvas { context, size in
            let marks: [Double?] = [usual?.lowerBound, usual?.upperBound, reference]
            let known: [Double] = (values + marks).compactMap { $0 }
            guard let low = known.min(), let high = known.max(), values.count > 1 else { return }
            let span = max(high - low, 0.0001)
            let inset: CGFloat = 4
            func y(_ value: Double) -> CGFloat { inset + (size.height - 2 * inset) * CGFloat(1 - (value - low) / span) }
            func x(_ index: Int) -> CGFloat { inset + (size.width - 2 * inset) * CGFloat(index) / CGFloat(values.count - 1) }
            if let usual {
                let rect = CGRect(x: 0, y: y(usual.upperBound), width: size.width, height: max(2, y(usual.lowerBound) - y(usual.upperBound)))
                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Palette.better.opacity(0.13)))
            }
            if let reference {
                var zero = Path()
                zero.move(to: CGPoint(x: 0, y: y(reference)))
                zero.addLine(to: CGPoint(x: size.width, y: y(reference)))
                context.stroke(zero, with: .color(Palette.axis.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            var path = Path(), alone = Path()
            var isDrawing = false
            var last: CGPoint?
            for (index, value) in values.enumerated() {
                guard let value else { isDrawing = false; continue }
                let point = CGPoint(x: x(index), y: y(value))
                // A day between two gaps is no line, but it was measured.
                if !isDrawing, index + 1 < values.count, values[index + 1] == nil {
                    alone.addEllipse(in: CGRect(x: point.x - 1.2, y: point.y - 1.2, width: 2.4, height: 2.4))
                }
                if isDrawing { path.addLine(to: point) } else { path.move(to: point) }
                isDrawing = true
                last = point
            }
            let shading = GraphicsContext.Shading.linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
            context.stroke(path, with: shading, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            context.fill(alone, with: shading)
            if let last {
                let dot = CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)
                context.fill(Path(ellipseIn: dot), with: .color(colors.last ?? Palette.accent))
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}
