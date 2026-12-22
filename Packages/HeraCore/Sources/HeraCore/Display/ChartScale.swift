import Foundation
import HeraBase

/// The words and lines around a chart: which days get a name, and how the numbers next to the grid read.
public extension ChartData {
    private var totalDays: Int { to - from + 1 }

    /// The days that get a name below the chart. Every day of a week, or four spread evenly, away from the edges where a name
    /// would be cut off.
    var ticks: [DayKey] {
        guard totalDays > 10 else { return (0..<max(totalDays, 0)).map { from + $0 } }
        return (0..<4).map { from + Int((Double($0) + 0.5) * Double(totalDays) / 4) }
    }

    /// "Mo", "14.9.", "Sep" or "Sep 2024", as exact as the time needs.
    func tickText(_ day: DayKey) -> String {
        if totalDays <= 10 { return HeraFormat.shortWeekday(day.weekday) }
        let month = String(HeraFormat.month(day.month).prefix(3))
        if totalDays > 800 { return "\(month) \(day.year)" }
        if totalDays > 300 { return month }
        return tr("\(day.dayOfMonth) \(month)", "\(day.dayOfMonth).\(day.month).")
    }

    /// The number next to a line of the grid. "48", not "48.0", when every line is a whole number.
    func axisText(_ value: Double, metric: MetricID) -> String {
        let isWhole = axis.allSatisfy { line in
            let shown = line * metric.shownFactor
            return abs(shown - shown.rounded()) < 1e-6
        }
        guard case .number = metric.info.format, isWhole else { return metric.text(value, withUnit: false) }
        return HeraFormat.number(value * metric.shownFactor)
    }

    /// Hours have 60 minutes: lines at 6h, 7h and 8h, never at 1h 40m. nil for metrics that aren't a time.
    internal static func timeAxis(low: Double, high: Double, metric: MetricID) -> [Double]? {
        let factor: Double
        switch metric.info.format {
        case .duration, .clock: factor = 1
        case .number, .signed:
            guard metric.isHoursAsTime else { return nil }
            factor = 60
        }
        let least = metric.info.minimumSpan * factor, first = low * factor, last = high * factor
        guard first.isFinite, last.isFinite, last >= first else { return [] }
        let extra = max(0, least - (last - first)) / 2
        let bottom = first >= 0 ? max(0, first - extra) : first - extra
        let top = max(last + extra, bottom + least)
        for step in timeSteps {
            let start = (bottom / step + 1e-9).rounded(.down) * step
            guard start + 3 * step >= top - 1e-9 else { continue }
            var lines = (0..<4).map { start + Double($0) * step }
            // A balance that is only below zero needs no empty line above it, and one above zero none below.
            if metric.isHoursAsTime, 2 * step >= least {
                if last <= lines[2] { lines.removeLast() } else if first >= lines[1] { lines.removeFirst() }
            }
            return lines.map { $0 / factor }
        }
        return nil
    }

    private static let timeSteps: [Double] = [1, 2, 5, 10, 15, 20, 30, 60, 120, 180, 240, 360, 480, 720, 1_440]
}
