import Foundation
import HeraBase
import HeraPrograms

/// Sensible starting points for an own goal: which direction, which value, which steps.
public enum GoalHelp {
    /// More steps, less caffeine. For values without a better side the person decides.
    public static func comparison(for metric: MetricID) -> Comparison {
        switch metric.info.direction {
        case .lowerIsBetter: .atMost
        case .higherIsBetter: .atLeast
        case .neutral: metric.info.group == .body || metric == .bedtime ? .atMost : .atLeast
        }
    }

    /// Size of one tap on "+": 500 steps, 0.5 kg, 5 or 15 minutes.
    public static func step(for metric: MetricID) -> Double {
        let info = metric.info
        switch info.format {
        case .clock: return 15
        case .duration: return info.minimumSpan <= 30 ? 5 : 15
        case .number(let decimals), .signed(let decimals):
            if metric.shownFactor != 1 { return 0.1 / metric.shownFactor }
            let raw = info.minimumSpan / (decimals > 0 ? 8 : info.minimumSpan >= 100 && info.gauge.upperBound <= 100 ? 20 : 4)
            let smallest = decimals > 0 ? 0.1 : 1
            guard raw > smallest else { return smallest }
            let power = pow(10, log10(raw).rounded(.down))
            return max(smallest, ([5, 2, 1].first { $0 * power <= raw + 1e-9 } ?? 1) * power)
        }
    }

    /// What can be set. Wide enough for everyone, but not nonsense.
    public static func limits(for metric: MetricID) -> ClosedRange<Double> {
        let gauge = metric.info.gauge, width = gauge.upperBound - gauge.lowerBound
        if case .clock = metric.info.format { return gauge.lowerBound - 240...gauge.upperBound + 240 }
        let isPercent = metric.info.unit.text == "%" || (metric.info.group == .scores && metric != .biologicalAge)
        if isPercent { return 0...100 }
        if gauge.lowerBound < 0 { return gauge.lowerBound - width...gauge.upperBound + width }
        return max(0, gauge.lowerBound - width / 2)...gauge.upperBound + width
    }

    /// Where the wheel starts: a reachable step from today's value, or the middle of the scale without one.
    public static func start(for metric: MetricID, current: Double?, comparison: Comparison) -> Double {
        let info = metric.info, step = step(for: metric), limits = limits(for: metric)
        let middle = (info.gauge.lowerBound + info.gauge.upperBound) / 2
        guard let current, current.isFinite else { return rounded(middle, to: step, in: limits) }
        // Half of what counts as a visible change on a chart. A tenth for percent scores, which use the whole scale.
        let distance = info.minimumSpan * (info.minimumSpan >= 100 && info.gauge.upperBound <= 100 ? 0.1 : 0.5)
        switch comparison {
        case .atLeast, .above: return rounded(current + distance, to: step, in: limits)
        case .atMost, .below: return rounded(current - distance, to: step, in: limits)
        case .equal, .between: return rounded(current, to: step, in: limits)
        }
    }

    public static func rounded(_ value: Double, to step: Double, in limits: ClosedRange<Double>) -> Double {
        // 0.1 + 0.2 stays 0.3 on the screen and in the file.
        let raw = (value / step).rounded() * step
        return Stats.clamp((raw * 1_000).rounded() / 1_000, limits.lowerBound, limits.upperBound)
    }

    /// The value today's distance is measured from: a week's average, or the latest reading for things measured now and then.
    public static func current(_ metric: MetricID, _ series: MetricSeries, today: DayKey) -> Double? {
        if case .latest = metric.info.daily { return series.latest(on: today, within: 90)?.value }
        return GoalProgress.weekAverage(metric, series.dictionary(from: today - 7, to: today), until: today, today: today)
    }

    /// Where a goal stands. A value that is measured only now and then (VO₂max, weight) stays valid for three months.
    public static func progress(_ plan: GoalPlan, _ series: MetricSeries, began: DayKey, today: DayKey) -> GoalProgress? {
        var values = series.dictionary(from: min(began, today) - 90, to: today)
        if case .latest = plan.metric.info.daily, let newest = series.latest(on: today, within: 90) { values[today] = newest.value }
        return GoalProgress(plan, values: values, began: began, today: today)
    }

    /// "2.3 kg to go", "Already reached".
    public static func distanceText(_ goal: ValueGoal, metric: MetricID, current: Double) -> String {
        guard !goal.isMet(by: current) else { return tr("You are already there", "Du bist schon dort") }
        let low = goal.value, high = goal.upper ?? goal.value
        let gap = abs(abs(low - current) <= abs(high - current) ? low - current : high - current)
        let text = amount(gap, metric, decimals: nil)
        return tr("\(text) to go", "Noch \(text)")
    }

    /// "About 0.4 kg a week until then". nil without a date, or when it is reached.
    public static func paceText(_ goal: ValueGoal, metric: MetricID, current: Double, today: DayKey, by: DayKey?) -> String? {
        guard let by, by > today + 6, !goal.isMet(by: current) else { return nil }
        let end = goal.upper.map { abs($0 - current) < abs(goal.value - current) ? $0 : goal.value } ?? goal.value
        let weekly = abs(end - current) / (Double(by - today) / 7)
        let text = amount(weekly, metric, decimals: weekly < 10 ? 1 : nil)
        return tr("About \(text) a week until then", "Etwa \(text) pro Woche bis dahin")
    }

    /// A difference in the metric's unit, without a sign: "2.3 kg", "45m" also for clock times.
    private static func amount(_ value: Double, _ metric: MetricID, decimals: Int?) -> String {
        switch metric.info.format {
        case .clock, .duration: return HeraFormat.duration(minutes: max(1, value))
        case .number, .signed:
            let unit = metric.shownUnit, number = HeraFormat.number(value * metric.shownFactor, decimals: max(metric.shownDecimals, decimals ?? 0))
            guard !unit.isEmpty else { return number }
            return unit == "%" && !HeraLanguage.isGerman ? number + "%" : number + "\u{00A0}" + unit
        }
    }
}
