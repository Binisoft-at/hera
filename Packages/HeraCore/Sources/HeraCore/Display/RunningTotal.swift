import Foundation
import HeraBase

/// A daily number added up over some days, next to the same number of days before: "so far" and "last time".
public struct RunningTotal: Equatable, Sendable {
    /// Sum up to and including each day, oldest first.
    public let current: [Double]
    /// The days before, the same way. nil when Hera doesn't know enough of them for a fair comparison.
    public let previous: [Double]?

    public var total: Double { current.last ?? 0 }
    public var previousTotal: Double? { previous?.last }

    /// Share of the earlier days that must have a value when the number is there every day (steps, energy).
    /// With fewer the watch was in a drawer, and "more than before" would be wrong.
    static let knownShare = 0.6

    /// nil without a single value in the period.
    /// - Parameter days: length of the period, `day` included.
    public init?(_ series: MetricSeries, metric: MetricID, endingOn day: DayKey, days: Int) {
        guard days > 0 else { return nil }
        let first = day - (days - 1)
        let now = series.values(from: first, to: day), before = series.values(from: first - days, to: first - 1)
        guard now.contains(where: { $0 != nil }) else { return nil }
        func sums(_ values: [Double?]) -> [Double] {
            var sum = 0.0
            return values.map { sum += max(0, $0 ?? 0); return sum }
        }
        current = sums(now)
        let known = before.count { $0 != nil }
        let reachesBack = series.first.map { $0 <= first - days } ?? false
        let isFair = Self.isOnlyOnSomeDays(metric) ? reachesBack || known > 0 : Double(known) >= Self.knownShare * Double(days)
        previous = isFair ? sums(before) : nil
    }

    /// Sets and weights exist only on training days, so a day without them is a real zero.
    private static func isOnlyOnSomeDays(_ metric: MetricID) -> Bool {
        switch metric {
        case .hardSets, .liftedVolume, .strengthMinutes, .cardioMinutes, .distanceCycling, .distanceSwimming: true
        default: false
        }
    }

    /// Change against the days before, 0.12 = 12 % more. nil when there was nothing before.
    public var change: Double? {
        guard let previousTotal, previousTotal > 0 else { return nil }
        return total / previousTotal - 1
    }

    /// "12%" with an arrow, spoken "12% more than before". No judgement: less can be a good week too.
    public var changeDelta: MetricDelta? {
        guard let change else { return nil }
        func delta(_ text: String, _ symbol: String, _ spoken: String) -> MetricDelta { MetricDelta(difference: change, text: text, symbol: symbol, spoken: spoken) }
        if abs(change) < 0.05 { return delta("", "equal", tr("About the same as before", "Etwa wie davor")) }
        // "340% more" only says that there was hardly anything before.
        if change > 2 { return delta(tr("> 200%", ">\u{00A0}200\u{00A0}%"), "arrow.up", tr("Much more than before", "Viel mehr als davor")) }
        let number = HeraFormat.number(abs(change) * 100), percent = tr("\(number)%", "\(number)\u{00A0}%")
        return change > 0 ? delta(percent, "arrow.up", tr("\(percent) more than before", "\(percent) mehr als davor"))
            : delta(percent, "arrow.down", tr("\(percent) less than before", "\(percent) weniger als davor"))
    }
}

public extension HeraFormat {
    /// "12.4 t" from a tonne on, otherwise "840 kg". For lifted weight, where five digits say nothing.
    static func lifted(kilograms: Double) -> String {
        abs(kilograms) >= 1_000 ? number(kilograms / 1_000, decimals: 1) + "\u{00A0}t" : number(kilograms) + "\u{00A0}kg"
    }

    /// "4.2 km", "850 m".
    static func distance(meters: Double) -> String {
        abs(meters) >= 1_000 ? number(meters / 1_000, decimals: 1) + "\u{00A0}km" : number(meters) + "\u{00A0}m"
    }
}
