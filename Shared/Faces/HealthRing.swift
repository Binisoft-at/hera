import SwiftUI
import WidgetKit
import HeraCore

/// Body, Mind and Soul as three parts of one ring, 0…100 each. Body stands at the top, Mind on the right, Soul on the left. A part nobody
/// knows anything about only has a dotted track. `body` is taken by View.
struct HealthRing: View {
    let body_: Double?
    let mind: Double?
    let soul: Double?
    let value: Double?
    var size: CGFloat
    var line: CGFloat
    /// Widgets are pictures: there the parts have their full length from the start.
    var isStill = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.widgetRenderingMode) private var mode
    @State private var grown = 0.0

    init(body: Double?, mind: Double?, soul: Double?, value: Double?, size: CGFloat, line: CGFloat) {
        body_ = body
        self.mind = mind
        self.soul = soul
        self.value = value
        self.size = size
        self.line = line
    }

    private static let gap = 8.0
    private static let span = 120 - gap

    var body: some View {
        ZStack {
            arc(.body, body_, from: 210)
            arc(.mind, mind, from: 330)
            arc(.soul, soul, from: 90)
            if let value {
                Text(verbatim: "\(Int(value.rounded()))")
                    .font(.system(size: size * (size < 150 ? 0.35 : 0.28), weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Palette.text)
            }
        }
        .frame(width: size, height: size)
        .onAppear { if reduceMotion { grown = 1 } else { withAnimation(.smooth(duration: Motion.gesture)) { grown = 1 } } }
        .animation(reduceMotion ? nil : .smooth(duration: Motion.gesture), value: [body_, mind, soul])
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MetricID.healthScore.title)
        .accessibilityValue(Self.spoken(body: body_, mind: mind, soul: soul, value: value))
    }

    /// "73, Stable, Body 80, Mind 68, Soul 69".
    static func spoken(body: Double?, mind: Double?, soul: Double?, value: Double?) -> String {
        let total = value.map { "\(Int($0.rounded())), \(HealthWord($0).title)" } ?? tr("No number yet", "Noch keine Zahl")
        let known: [(HealthPillar, Double?)] = [(.body, body), (.mind, mind), (.soul, soul)]
        let parts = known.compactMap { pillar, value in value.map { "\(pillar.title) \(Int($0.rounded()))" } }
        return ([total] + parts).joined(separator: ", ")
    }

    /// The round ends reach past the line, so it begins and ends that much earlier: the gaps look the same at every size.
    private func arc(_ pillar: HealthPillar, _ value: Double?, from start: Double) -> some View {
        let cap = Double(line / max(1, size - line)) * 180 / .pi, length = Self.span - 2 * cap, begin = (Self.gap / 2 + cap) / 360
        let filled = length * min(1, max(0.02, (value ?? 0) / 100)) * (isStill ? 1 : grown)
        return ZStack {
            Circle()
                .inset(by: line / 2)
                .trim(from: begin, to: begin + length / 360)
                .stroke(Palette.track, style: value == nil ? StrokeStyle(lineWidth: line * 0.4, lineCap: .round, dash: [0.1, line * 0.8])
                    : StrokeStyle(lineWidth: line, lineCap: .round))
                // On a tinted face every colour becomes the same, and only the opacity is left.
                .opacity(isStill && mode != .fullColor ? 0.25 : 1)
            if value != nil {
                Circle()
                    .inset(by: line / 2)
                    .trim(from: begin, to: begin + filled / 360)
                    .stroke(AngularGradient(colors: pillar.gradient, center: .center, startAngle: .zero, endAngle: .degrees(Self.gap / 2 + Self.span)),
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
            }
        }
        .rotationEffect(.degrees(start))
    }
}

extension HealthRing {
    /// With the numbers of one day.
    init(_ standing: HealthStanding?, size: CGFloat, line: CGFloat) {
        self.init(body: standing?[.body]?.value, mind: standing?[.mind]?.value, soul: standing?[.soul]?.value, value: standing?.value, size: size, line: line)
    }

    /// With the numbers of the snapshot, for widgets and complications.
    init(_ health: HeraSnapshot.Health, size: CGFloat, line: CGFloat) {
        self.init(body: health.body.map(Double.init), mind: health.mind.map(Double.init), soul: health.soul.map(Double.init), value: health.value.map(Double.init),
                  size: size, line: line)
        isStill = true
    }
}
