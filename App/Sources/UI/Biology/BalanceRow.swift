import SwiftUI
import HeraCore

/// Which side is which, once above all rows.
struct BalanceHeader: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            HStack {
                Label(tr("younger", "jünger"), systemImage: "arrow.left").foregroundStyle(Palette.better)
                Spacer()
                HStack(spacing: 4) {
                    Text(tr("older", "älter"))
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(Palette.worse)
            }
            .fontWeight(.semibold)
            // Large text has no room for it, and there every row says "years" itself.
            if !BalanceRow.isStacked(typeSize) { Text(tr("years", "Jahre")).foregroundStyle(Palette.label) }
        }
        .font(.caption)
        .padding(.bottom, 4)
        .accessibilityHidden(true)
    }
}

/// One row of the balance around the own age: a bar to the left makes younger, to the right older. The name stands on the free side, so rows
/// without space between them share one line in the middle.
struct BalanceRow: View {
    let title: String
    /// nil when nothing is known.
    let years: Double?
    /// The longest bar of the card, in years.
    let widest: Double
    var symbol: String?
    /// "4/6" while values are missing.
    var known: (have: Int, all: Int)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 44
    /// Room for "−10.4" at the end of the longest bar.
    @ScaledMetric(relativeTo: .subheadline) private var numberWidth: CGFloat = 50

    static let thickness: CGFloat = 18
    /// From here on names need the whole width.
    static func isStacked(_ size: DynamicTypeSize) -> Bool { size >= .xxLarge }

    var body: some View {
        Group {
            if Self.isStacked(typeSize) { stacked } else { beside }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([BioTexts.years(years), known.map { tr("\($0.have) of \($0.all) values", "\($0.have) von \($0.all) Werten") }].compactMap { $0 }.joined(separator: ", "))
    }

    private var isMoving: Bool { abs(years ?? 0) >= BioAgeResult.visibleYears }
    private var isYounger: Bool { isMoving && (years ?? 0) < 0 }
    private var knownText: String? { known.map { "\($0.have)/\($0.all)" } }
    private var share: CGFloat { CGFloat(min(1, abs(years ?? 0) / max(widest, 0.01))) }

    private var beside: some View {
        GeometryReader { proxy in
            let half = proxy.size.width / 2
            ZStack {
                Rectangle().fill(Palette.hairline).frame(width: 1.5)
                HStack(spacing: 0) {
                    Group { if isYounger { bar(room: half - numberWidth) } else { name(isLeading: false) } }.frame(width: half, alignment: .trailing)
                    Group { if isYounger { name(isLeading: true) } else { rest(room: half - numberWidth) } }.frame(width: half, alignment: .leading)
                }
                if !isMoving { Circle().fill(Palette.axis).frame(width: 8, height: 8).padding(2).background(Palette.card, in: .circle) }
            }
        }
        .frame(height: height)
    }

    /// To the right of the line when nothing makes younger: the bar, or the word.
    @ViewBuilder private func rest(room: CGFloat) -> some View {
        if isMoving { bar(room: room) } else { value.padding(.leading, Space.medium) }
    }

    private func bar(room: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: isYounger ? 5 : 0, bottomLeadingRadius: isYounger ? 5 : 0,
                                           bottomTrailingRadius: isYounger ? 0 : 5, topTrailingRadius: isYounger ? 0 : 5, style: .continuous)
        return HStack(spacing: 7) {
            if isYounger { value }
            shape.fill(YearsText.fill(years)).frame(width: max(4, room * share), height: Self.thickness)
            if !isYounger { value }
        }
    }

    private var value: some View {
        Text(isMoving ? HeraFormat.signed(years ?? 0, decimals: 1) : BioTexts.years(years))
            .font(isMoving ? .subheadline.weight(.semibold) : .footnote)
            .foregroundStyle(YearsText.color(years))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }

    private func name(isLeading: Bool) -> some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).imageScale(.small).foregroundStyle(Palette.label).frame(width: 18) }
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
            if let knownText { Text(knownText).font(.caption).foregroundStyle(Palette.label).monospacedDigit() }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(isLeading ? .leading : .trailing, Space.medium)
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text([title, knownText].compactMap { $0 }.joined(separator: " ")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            YearsText(years: years)
            GeometryReader { proxy in
                let half = proxy.size.width / 2, length = max(4, half * share)
                ZStack(alignment: .leading) {
                    if isMoving { Rectangle().fill(YearsText.fill(years)).frame(width: length, height: 10).offset(x: isYounger ? half - length : half) }
                    Rectangle().fill(Palette.axis).frame(width: 1.5).offset(x: half - 0.75)
                }
            }
            // The zero line stands out above and below the bar.
            .frame(height: 18)
        }
        .padding(.vertical, Space.small)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}
