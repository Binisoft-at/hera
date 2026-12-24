import SwiftUI
import HeraCore

/// What the finger reads, above the chart and never under the finger.
struct ChartBubble: View {
    let value: String
    var moment: String?
    var symbol: String?
    var tint: Color = Palette.label
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.system(.headline, design: .rounded)).foregroundStyle(Palette.text)
                if let moment { Text(moment).font(.footnote).foregroundStyle(Palette.label) }
            }
            if let note {
                HStack(spacing: 4) {
                    if let symbol { Image(systemName: symbol).imageScale(.small).foregroundStyle(tint) }
                    Text(note).foregroundStyle(Palette.body)
                }
                .font(.caption)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, Space.medium)
        .frame(minWidth: 92, minHeight: ChartSize.header, alignment: .leading)
        .background(Palette.raised, in: .rect(cornerRadius: ChartSize.bubbleCorner, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The line above a chart: its numbers, or the bubble while a finger reads. It keeps its height, so nothing below moves.
struct ChartHeader<Facts: View>: View {
    /// Where the finger is. nil = nobody reads.
    let x: CGFloat?
    let bubble: ChartBubble?
    @ViewBuilder var facts: Facts

    @ScaledMetric(relativeTo: .headline) private var height = ChartSize.header

    var body: some View {
        facts
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .opacity(bubble == nil ? 1 : 0)
            .overlay {
                if let x, let bubble { AboveFinger(x: x) { bubble }.transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.12), value: bubble == nil)
    }
}

/// Puts its content in the middle above the finger, but never over the edge.
private struct AboveFinger: Layout {
    let x: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: subviews.first?.sizeThatFits(proposal) ?? .zero)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let bubble = subviews.first else { return }
        let width = min(bounds.width, bubble.sizeThatFits(.unspecified).width)
        let left = min(max(0, x - width / 2), bounds.width - width)
        bubble.place(at: CGPoint(x: bounds.minX + left, y: bounds.maxY), anchor: .bottomLeading, proposal: ProposedViewSize(width: width, height: nil))
    }
}

/// The line down from the bubble and the point on the chart it belongs to.
struct FingerMark: View {
    let x: CGFloat
    /// nil where the chart has a gap.
    let y: CGFloat?
    let tint: Color
    var top: CGFloat = 0
    let bottom: CGFloat

    var body: some View {
        ZStack {
            Rectangle().fill(Palette.text.opacity(0.55)).frame(width: 1.5, height: max(0, bottom - top)).position(x: x, y: (top + bottom) / 2)
            if let y {
                Circle().fill(Palette.card).frame(width: 2 * ChartSize.touchedRing).position(x: x, y: y)
                Circle().fill(tint).frame(width: 2 * ChartSize.touched).position(x: x, y: y)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
