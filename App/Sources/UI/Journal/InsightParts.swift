import SwiftUI
import HeraCore

/// How sure a pattern is, in words and with a symbol.
struct InsightTierPill: View {
    let tier: InsightTier

    var body: some View { Pill(text: tier.title, symbol: symbol, tint: tint) }

    private var symbol: String {
        switch tier {
        case .collecting: "hourglass"
        case .early: "hourglass.bottomhalf.filled"
        case .notSeparable: "link"
        case .noClearLink: "equal"
        case .likely: "circle.lefthalf.filled"
        case .strong: "checkmark.seal.fill"
        }
    }

    private var tint: Color { tier.isFinding ? Palette.info : Palette.label }
}

/// Two averages next to each other: a number, how many days it stands on, and a bar that starts at zero.
struct ComparisonBars: View {
    struct Side {
        var title: String
        var value: Double?
        var days: Int
        var tint: Color
    }

    let metric: MetricID
    let first: Side
    let second: Side

    private var top: Double { max(first.value ?? 0, second.value ?? 0, metric.info.group == .scores ? 100 : 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            row(first)
            row(second)
        }
    }

    private func row(_ side: Side) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                Text(side.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(tr(side.days == 1 ? "1 day" : "\(side.days) days", side.days == 1 ? "1 Tag" : "\(side.days) Tage")).font(.caption).foregroundStyle(Palette.label)
                Spacer(minLength: Space.small)
                Text(metric.text(side.value)).font(.headline).foregroundStyle(Palette.text).monospacedDigit()
            }
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.track.opacity(0.6))
                    Capsule().fill(side.tint).frame(width: space.size.width * share(side.value))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func share(_ value: Double?) -> CGFloat {
        guard let value, top > 0, value > 0 else { return 0 }
        return CGFloat(min(1, value / top))
    }
}
