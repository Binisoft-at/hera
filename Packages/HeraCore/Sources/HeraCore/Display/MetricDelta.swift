import Foundation
import HeraBase

/// How far today's value is from the usual one, for the corner next to the big number.
public struct MetricDelta: Equatable, Sendable {
    /// Today's value minus the usual one.
    public var difference: Double
    /// "+4 ms", "23m". Empty when both read the same: then the sign says it all.
    public var text: String
    /// Up or down for more or less, right or left for later or earlier, `equal` for the same. Never a judgement.
    public var symbol: String
    /// The same in words, for VoiceOver and for places with room: "23m later", "As usual".
    public var spoken: String

    init(difference: Double, text: String, symbol: String, spoken: String) {
        self.difference = difference
        self.text = text
        self.symbol = symbol
        self.spoken = spoken
    }

    /// nil while there is no usual value to compare with, see `MetricGlance.baseline`.
    public init?(_ glance: MetricGlance) {
        guard let value = glance.value, let median = glance.baseline, (value - median).isFinite else { return nil }
        let metric = glance.metric, gap = Self.shown(value, metric) - Self.shown(median, metric), isSame: Bool
        var arrows = (more: "arrow.up", less: "arrow.down"), words: String?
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
            text = HeraFormat.duration(minutes: abs(gap))
            words = gap > 0 ? tr("\(text) later", "\(text) später") : tr("\(text) earlier", "\(text) früher")
            arrows = ("arrow.right", "arrow.left")
        }
        symbol = isSame ? "equal" : gap > 0 ? arrows.more : arrows.less
        spoken = isSame ? tr("As usual", "Wie sonst") : words ?? text
        if isSame { text = "" }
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
    /// The average of a chart next to the one before it: "3" with an arrow, spoken "3 more than before". The arrow says the direction, so the
    /// text has no sign. Empty when both read the same.
    static func comparedWithBefore(_ gap: Double, _ metric: MetricID) -> MetricDelta {
        guard gap.isFinite else { return MetricDelta(difference: 0, text: "", symbol: "equal", spoken: "") }
        let amount = switch metric.info.format {
        case .number, .signed:
            metric.isHoursAsTime ? HeraFormat.duration(minutes: abs(gap) * 60)
                : HeraFormat.number(abs(gap) * metric.shownFactor, decimals: metric.shownDecimals)
        case .duration, .clock: HeraFormat.duration(minutes: abs(gap))
        }
        guard amount.contains(where: { $0.isNumber && $0 != "0" }) else {
            return MetricDelta(difference: gap, text: "", symbol: "equal", spoken: tr("the same as before", "wie davor"))
        }
        let isClock = if case .clock = metric.info.format { true } else { false }
        let symbol = isClock ? (gap > 0 ? "arrow.right" : "arrow.left") : (gap > 0 ? "arrow.up" : "arrow.down")
        return MetricDelta(difference: gap, text: amount, symbol: symbol, spoken: sentence(amount, gap, metric))
    }

    private static func sentence(_ amount: String, _ gap: Double, _ metric: MetricID) -> String {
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
