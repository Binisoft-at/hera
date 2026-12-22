import Foundation
import HeraBase

/// How far today's value is from the usual one, for the corner next to the big number.
public struct MetricDelta: Equatable, Sendable {
    /// Today's value minus the usual one.
    public var difference: Double
    /// "+4 ms", "23m later", or "As usual" when it rounds to nothing.
    public var text: String
    /// Arrow for the direction, never a judgement.
    public var symbol: String

    /// nil while there are fewer than 7 values to compare with.
    public init?(_ glance: MetricGlance) {
        guard let value = glance.value, glance.range.days >= 7, let median = glance.range.median else { return nil }
        let metric = glance.metric, gap = value - median
        guard gap.isFinite else { return nil }
        difference = gap
        let isSmall: Bool
        switch metric.info.format {
        case .number, .signed:
            let decimals = metric.shownDecimals, shown = gap * metric.shownFactor
            isSmall = abs(shown) < 0.5 * pow(10, -Double(decimals))
            let unit = metric.shownUnit, number = HeraFormat.signed(shown, decimals: decimals)
            text = unit.isEmpty ? number : unit == "%" && !HeraLanguage.isGerman ? number + "%" : number + "\u{00A0}" + unit
        case .duration:
            isSmall = abs(gap) < 0.5
            text = (gap > 0 ? "+" : "−") + HeraFormat.duration(minutes: abs(gap))
        case .clock:
            isSmall = abs(gap) < 0.5
            let minutes = HeraFormat.duration(minutes: abs(gap))
            text = gap > 0 ? tr("\(minutes) later", "\(minutes) später") : tr("\(minutes) earlier", "\(minutes) früher")
        }
        symbol = isSmall ? "equal" : gap > 0 ? "arrow.up" : "arrow.down"
        if isSmall { text = tr("As usual", "Wie sonst") }
    }
}
