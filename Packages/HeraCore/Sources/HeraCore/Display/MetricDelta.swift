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

    /// nil while there is no usual value to compare with, see `MetricGlance.baseline`.
    public init?(_ glance: MetricGlance) {
        guard let value = glance.value, let median = glance.baseline else { return nil }
        let metric = glance.metric, gap = value - median
        guard gap.isFinite else { return nil }
        difference = gap
        let isSmall: Bool
        switch metric.info.format {
        case .signed where metric.isHoursAsTime:
            isSmall = abs(gap * 60) < 0.5
            text = metric.text(gap)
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

public extension MetricDelta {
    /// "3 more than before", "12m later than before": the average of a chart next to the one before it.
    static func comparedWithBefore(_ gap: Double, _ metric: MetricID) -> String {
        guard gap.isFinite else { return "" }
        let amount = switch metric.info.format {
        case .number, .signed:
            metric.isHoursAsTime ? HeraFormat.duration(minutes: abs(gap) * 60)
                : HeraFormat.number(abs(gap) * metric.shownFactor, decimals: metric.shownDecimals)
        case .duration, .clock: HeraFormat.duration(minutes: abs(gap))
        }
        guard amount.contains(where: { $0.isNumber && $0 != "0" }) else { return tr("the same as before", "wie davor") }
        if case .clock = metric.info.format {
            return gap > 0 ? tr("\(amount) later than before", "\(amount) später als davor") : tr("\(amount) earlier than before", "\(amount) früher als davor")
        }
        return gap > 0 ? tr("\(amount) more than before", "\(amount) mehr als davor") : tr("\(amount) less than before", "\(amount) weniger als davor")
    }
}
