import Foundation
import HeraBase

/// How far today's value is from the usual one, for the corner next to the big number.
public struct MetricDelta: Equatable, Sendable {
    /// Today's value minus the usual one.
    public var difference: Double
    /// "+4 ms", "23m later", or "As usual" when both read the same.
    public var text: String
    /// Arrow for the direction, never a judgement.
    public var symbol: String

    /// nil while there is no usual value to compare with, see `MetricGlance.baseline`.
    public init?(_ glance: MetricGlance) {
        guard let value = glance.value, let median = glance.baseline, (value - median).isFinite else { return nil }
        let metric = glance.metric, gap = Self.shown(value, metric) - Self.shown(median, metric), isSame: Bool
        difference = value - median
        switch metric.info.format {
        case .signed where metric.isHoursAsTime:
            isSame = gap == 0
            text = metric.text(gap / 60)
        case .number, .signed:
            let decimals = metric.shownDecimals
            isSame = abs(gap) < 0.5 * pow(10, -Double(decimals))
            let unit = metric.shownUnit, number = HeraFormat.signed(gap, decimals: decimals)
            text = unit.isEmpty ? number : unit == "%" && !HeraLanguage.isGerman ? number + "%" : number + "\u{00A0}" + unit
        case .duration:
            isSame = gap == 0
            text = (gap > 0 ? "+" : "−") + HeraFormat.duration(minutes: abs(gap))
        case .clock:
            isSame = gap == 0
            let minutes = HeraFormat.duration(minutes: abs(gap))
            text = gap > 0 ? tr("\(minutes) later", "\(minutes) später") : tr("\(minutes) earlier", "\(minutes) früher")
        }
        symbol = isSame ? "equal" : gap > 0 ? "arrow.up" : "arrow.down"
        if isSame { text = tr("As usual", "Wie sonst") }
    }

    /// The number people read, in its own unit or in minutes. The difference is taken between two of these: "56" next to
    /// "usually 56" is never one apart.
    private static func shown(_ value: Double, _ metric: MetricID) -> Double {
        switch metric.info.format {
        case .signed where metric.isHoursAsTime: (value * 60).rounded()
        case .number, .signed: Double(String(format: "%.\(metric.shownDecimals)f", value * metric.shownFactor)) ?? value * metric.shownFactor
        case .duration, .clock: value.rounded()
        }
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
        // "Less" of something below zero could mean both directions.
        if case .signed = metric.info.format {
            return gap > 0 ? tr("\(amount) higher than before", "\(amount) höher als davor") : tr("\(amount) lower than before", "\(amount) niedriger als davor")
        }
        return gap > 0 ? tr("\(amount) more than before", "\(amount) mehr als davor") : tr("\(amount) less than before", "\(amount) weniger als davor")
    }
}
