import SwiftUI
import HeraCore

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
