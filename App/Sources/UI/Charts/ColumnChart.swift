import SwiftUI
import Charts
import HeraCore

/// A few columns next to each other, for weeks or days: parts on top of each other with a fine seam between them, or two kinds side by side.
/// Hold a finger on it to read a column.
struct ColumnChart<Legend: View>: View {
    struct Piece: Identifiable {
        let column: String
        /// Kinds that stand side by side. The one that comes first stands on the left.
        var kind = ""
        let low: Double
        let high: Double
        let color: Color
        /// Only the upper end of a column is round.
        let isTop: Bool
        var id: String { "\(column) \(kind) \(low)" }
    }

    let columns: [String]
    let pieces: [Piece]
    /// The lines of the grid, from the floor to the top.
    let lines: [Double]
    var average: Double?
    var tint = Palette.label
    var text: (Double) -> String = { HeraFormat.number($0) }
    /// What a touched column says. nil when it has nothing.
    let bubble: (String) -> ChartBubble?
    /// Stands above the bars until a finger reads them.
    @ViewBuilder let legend: Legend

    @State private var finger: (x: CGFloat, column: String)?
    @State private var width: CGFloat = 0

    static var height: CGFloat { 150 }

    /// Parts on top of each other, two points apart.
    static func stack(_ column: String, _ parts: [(amount: Double, color: Color)], opacity: Double, top: Double) -> [Piece] {
        let known = parts.filter { $0.amount > 0 }, seam = ChartSize.air / height * top
        var low = 0.0, pieces: [Piece] = []
        for (index, part) in known.enumerated() {
            let start = index == 0 ? low : low + min(seam, part.amount / 2)
            pieces.append(Piece(column: column, low: start, high: low + part.amount, color: part.color.opacity(opacity), isTop: index == known.count - 1))
            low += part.amount
        }
        return pieces
    }

    var body: some View {
        let shown = finger.flatMap { bubble($0.column) }
        VStack(alignment: .leading, spacing: Space.medium) {
            ChartHeader(x: shown == nil ? nil : finger?.x, bubble: shown) { legend }
            chart(shown == nil ? nil : finger?.column).frame(height: Self.height + ChartSize.hours).chartReveal()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sensoryFeedback(.selection, trigger: finger?.column) { _, new in new != nil }
        // Eight names have to fit below the bars.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var isPaired: Bool { Set(pieces.map(\.kind)).count > 1 }
    private var top: Double { max(lines.last ?? 1, 1) }

    /// All bars of a column together. On a wide page they don't grow into blocks.
    private var span: CGFloat {
        let room = max(0, width - ChartSize.axisColumn) / CGFloat(max(columns.count, 1))
        return isPaired ? min(36, room * 0.72) : min(22, room * 0.56)
    }

    private func chart(_ touched: String?) -> some View {
        Chart {
            ForEach(pieces) { piece in bar(piece, isQuiet: touched != nil && touched != piece.column) }
            if let average {
                RuleMark(y: .value("Average", average)).foregroundStyle(Palette.label).lineStyle(StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [0.5, 4.5]))
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: columns)
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let name = value.as(String.self) { Text(name).font(.caption2).foregroundStyle(Palette.axis) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: lines) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: ChartSize.grid)).foregroundStyle(Palette.hairline)
                if let number = value.as(Double.self), average.map({ abs($0 - number) > 14 / Self.height * top }) ?? true {
                    AxisValueLabel { Text(text(number)).font(.caption2).foregroundStyle(Palette.axis) }
                }
            }
            if let average {
                AxisMarks(position: .trailing, values: [average]) { _ in
                    AxisValueLabel { AverageBadge(text: text(average), tint: tint) }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    Color.clear.chartScrub { x in
                        finger = x.flatMap { x in proxy.value(atX: min(max(0, x - plot.minX), plot.width - 1), as: String.self).map { (x: x, column: $0) } }
                    }
                }
            }
        }
    }

    private func bar(_ piece: Piece, isQuiet: Bool) -> some ChartContent {
        let corner = piece.isTop ? min(ChartSize.bar, span / (isPaired ? 5 : 3)) : 0
        return BarMark(x: .value("Day", piece.column), yStart: .value("From", piece.low), yEnd: .value("To", piece.high), width: .ratio(isPaired ? 0.88 : 1))
            .position(by: .value("Kind", piece.kind), span: .fixed(span))
            .foregroundStyle(piece.color.opacity(isQuiet ? 0.45 : 1))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous))
    }
}

/// Names the bars by colour and by place, so nobody needs to tell the colours apart.
struct ColumnLegend: View {
    struct Item: Identifiable {
        let title: String
        var place: String?
        let color: Color
        var id: String { title }
    }

    let items: [Item]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.large) { rows }
            VStack(alignment: .leading, spacing: 4) { rows }
        }
        .accessibilityHidden(true)
    }

    private var rows: some View {
        ForEach(items) { item in
            HStack(spacing: 6) {
                Circle().fill(item.color).frame(width: 9, height: 9)
                Text(item.title + (item.place.map { " (" + $0 + ")" } ?? "")).font(.caption).foregroundStyle(Palette.label)
            }
        }
    }
}
