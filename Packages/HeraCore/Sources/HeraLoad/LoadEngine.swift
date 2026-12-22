import Foundation
import HeraBase

/// One word for how this week compares with the weeks before. It describes the training, it predicts nothing.
public enum LoadStatus: String, Codable, CaseIterable, Sendable {
    /// Fewer than 21 days since the first training.
    case calibrating
    /// Fewer than four known days this week, or nothing before it.
    case noData
    /// Marked as sick; the word from before is kept in `LoadSummary.frozen`.
    case paused
    case peaking, easingOff, detraining, maintaining, productive, overreaching, high
}

/// Which gauge is asked for, and what keeps a jump from a tiny base from being called high.
public enum LoadGauge: Sendable {
    case cardio
    /// `highestSets`: the most sets one muscle got in the seven days up to each day (`MuscleEngine.highestWeeklySets`).
    /// `ceiling`: the upper weekly target from George's profile.
    case muscular(highestSets: [DayKey: Double] = [:], ceiling: Double = 20)
}

public struct LoadSummary: Codable, Equatable, Sendable {
    public var day: DayKey
    /// Load points of the last seven days.
    public var week: Double?
    /// The usual week: a six-week average of the days before those seven.
    public var usualWeek: Double?
    /// `week` compared with `usualWeek`, 1 = the same.
    public var ratio: Double?
    public var status: LoadStatus
    /// The last word before a sick day.
    public var frozen: LoadStatus?
    /// Days since the first training, this one included.
    public var historyDays: Int
    /// The word is based on fewer than seven weeks.
    public var isProvisional: Bool

    public init(day: DayKey, week: Double? = nil, usualWeek: Double? = nil, ratio: Double? = nil, status: LoadStatus,
                frozen: LoadStatus? = nil, historyDays: Int = 0, isProvisional: Bool = false) {
        self.day = day
        self.week = week
        self.usualWeek = usualWeek
        self.ratio = ratio
        self.status = status
        self.frozen = frozen
        self.historyDays = historyDays
        self.isProvisional = isProvisional
    }

    /// The usual range of the gauge. A convention (Apple calls ±20 % steady), not a safe zone.
    public var band: ClosedRange<Double>? {
        usualWeek.map { LoadEngine.lowRatio * $0...LoadEngine.highRatio * $0 }
    }

    /// `ratio`, only where the engine itself calls the week high. A comeback on a small base, the first weeks and sick days
    /// have a ratio as well, but it means nothing.
    public var highRatio: Double? { status == .high || status == .overreaching ? ratio : nil }

    /// Right end of the gauge.
    public var scaleEnd: Double? {
        guard let week, let usualWeek else { return nil }
        return max(1.4 * LoadEngine.highRatio * usualWeek, 1.1 * week)
    }
}

/// Cardio Load and Muscular Load. The last seven days are left out of the usual week, otherwise a week would be compared
/// partly with itself.
public enum LoadEngine {
    public static let daysNeeded = 21
    static let daysUntilSettled = 49
    static let lowRatio = 0.8, steadyRatio = 1.05, highRatio = 1.3
    /// The usual time constant of fitness, about six weeks.
    static let timeConstant = 42.0
    /// Older days have less than 5 % of the weight.
    static let longestMemory = 126
    static let knownDaysNeeded = 4
    /// Below this usual week a ratio says nothing.
    static let smallestUsualWeek = 60.0
    /// 150 minutes at half of the heart rate reserve, the WHO minimum. Up to here a week is never "high".
    static let modestCardioWeek = 125.0

    public static func summary(on day: DayKey, loads: [DayKey: Double], recovery: [DayKey: Double] = [:],
                               modes: [DayKey: DayMode] = [:], gauge: LoadGauge, today: DayKey) -> LoadSummary {
        summaries(from: day, to: day, loads: loads, recovery: recovery, modes: modes, gauge: gauge, today: today)[0]
    }

    /// One summary per day, oldest first. A day without a key in `loads` is unknown and never counts as zero.
    /// `today` is still running, so for it the better one of the weeks ending today and yesterday counts; otherwise every
    /// morning would look like a break.
    public static func summaries(from first: DayKey, to last: DayKey, loads: [DayKey: Double], recovery: [DayKey: Double] = [:],
                                 modes: [DayKey: DayMode] = [:], gauge: LoadGauge, today: DayKey) -> [LoadSummary] {
        guard first <= last else { return [] }
        let known = loads.filter { $0.value >= 0 && $0.value.isFinite }
        guard let start = known.lazy.filter({ $0.value > 0 }).map(\.key).min(), start <= last else {
            return DayKey.range(first, last).map { LoadSummary(day: $0, status: .calibrating) }
        }
        // Peaking looks 42 days back and a pause up to 60 days; with the memory and the week that is everything needed.
        let begin = max(known.keys.min() ?? start, first - (longestMemory + 7 + 42 + longestPause))
        let engine = LoadSeries(begin: begin, end: last, start: start, loads: known, today: today)
        return DayKey.range(first, last).map { day in
            guard day >= start else { return LoadSummary(day: day, status: .calibrating) }
            var summary = engine.summary(on: day, recovery: recovery, gauge: gauge)
            if modes[day] == .sick {
                let before = (1...longestPause).map { day - $0 }.first { modes[$0] != .sick } ?? day
                summary.frozen = before >= start ? engine.summary(on: before, recovery: recovery, gauge: gauge).status : .calibrating
                summary.status = .paused
            }
            return summary
        }
    }

    /// Longest illness for which the word from before is kept.
    static let longestPause = 60

    /// Mean of the known days, weighted with e^(−age / 42 days). `values` is oldest first. nil when nothing is known.
    static func average(_ values: some BidirectionalCollection<Double?>) -> Double? {
        let decay = exp(-1 / timeConstant)
        var weight = 1.0, sum = 0.0, weights = 0.0
        for value in values.suffix(longestMemory).reversed() {
            if let value {
                sum += value * weight
                weights += weight
            }
            weight *= decay
        }
        return weights > 0 ? sum / weights : nil
    }

    /// Load of seven days, scaled up when up to three of them are unknown.
    static func week(_ values: some Collection<Double?>) -> Double? {
        let known = values.compactMap { $0 }
        return known.count >= knownDaysNeeded ? known.reduce(0, +) * 7 / Double(known.count) : nil
    }
}

/// A person's usual Recovery: the mean of the last 28 days, kept between 40 and 75 so that a very good or bad month
/// doesn't move the goalposts. 60 until seven values exist.
enum UsualRecovery {
    static func value(before day: DayKey, _ recovery: [DayKey: Double]) -> Double {
        let values = mean(ending: day - 1, days: 28, needed: 7, recovery)
        return Stats.clamp(values ?? 60, 40, 75)
    }

    static func mean(ending day: DayKey, days: Int, needed: Int, _ recovery: [DayKey: Double]) -> Double? {
        let values = day.lastDays(days).compactMap { recovery[$0] }.filter { $0 >= 0 && $0 <= 100 }
        return values.count >= needed ? Stats.mean(values) : nil
    }
}

/// The daily numbers behind the status words, computed once for a whole stretch of days.
private struct LoadSeries {
    let begin: DayKey
    let start: DayKey
    let today: DayKey
    private var averages: [Double?] = []
    private var weeks: [(week: Double, usual: Double)?] = []

    init(begin: DayKey, end: DayKey, start: DayKey, loads: [DayKey: Double], today: DayKey) {
        self.begin = begin
        self.start = start
        self.today = today
        let values = DayKey.range(begin, end).map { loads[$0] }
        averages = values.indices.map { LoadEngine.average(values[...$0]) }
        weeks = values.indices.map { index in
            guard index >= 7, let week = LoadEngine.week(values[(index - 6)...index]), let usual = averages[index - 7] else { return nil }
            return (week, 7 * usual)
        }
    }

    private func index(_ day: DayKey) -> Int { day - begin }
    private func historyDays(_ day: DayKey) -> Int { day - start + 1 }

    private func week(_ day: DayKey) -> (week: Double, usual: Double)? {
        guard weeks.indices.contains(index(day)) else { return nil }
        let own = weeks[index(day)]
        guard day == today, index(day) > 0, let before = weeks[index(day) - 1] else { return own }
        guard let own, own.week >= before.week else { return before }
        return own
    }

    private func ratio(_ day: DayKey) -> Double? {
        week(day).map { $0.week / max($0.usual, LoadEngine.smallestUsualWeek) }
    }

    func summary(on day: DayKey, recovery: [DayKey: Double], gauge: LoadGauge) -> LoadSummary {
        let history = historyDays(day)
        var summary = LoadSummary(day: day, status: .calibrating, historyDays: history,
                                  isProvisional: history < LoadEngine.daysUntilSettled)
        let numbers = week(day)
        summary.week = numbers?.week
        summary.usualWeek = numbers?.usual
        summary.ratio = ratio(day)
        guard history >= LoadEngine.daysNeeded else { return summary }
        guard let numbers, let ratio = summary.ratio else {
            summary.status = .noData
            return summary
        }
        summary.status = status(day, ratio: ratio, week: numbers.week, recovery: recovery, gauge: gauge)
        return summary
    }

    private func status(_ day: DayKey, ratio: Double, week: Double, recovery: [DayKey: Double], gauge: LoadGauge) -> LoadStatus {
        if ratio < LoadEngine.lowRatio {
            let recent = (0..<21).map { day - $0 }.filter { historyDays($0) >= LoadEngine.daysNeeded }.map { self.ratio($0) }
            let lowDays = recent.prefix { ($0 ?? 1) < LoadEngine.lowRatio }.count
            if isPeaking(day, recent: recent, lowDays: lowDays, recovery: recovery) { return .peaking }
            return lowDays < 7 ? .easingOff : .detraining
        }
        if ratio < LoadEngine.steadyRatio { return .maintaining }
        if ratio <= LoadEngine.highRatio || isModest(day, week: week, gauge: gauge) { return .productive }
        // Two of three days have to be known; one bad night is not a trend.
        if let recent = UsualRecovery.mean(ending: day, days: 3, needed: 2, recovery),
           recent < UsualRecovery.value(before: day, recovery) - 10 { return .overreaching }
        return .high
    }

    /// Fresh after a hard block: a high week within three weeks, a short dip since, and little of the base lost.
    private func isPeaking(_ day: DayKey, recent: [Double?], lowDays: Int, recovery: [DayKey: Double]) -> Bool {
        guard lowDays <= 14, let highest = recent.compactMap({ $0 }).max(), highest >= 1.1,
              let current = averages[index(day)] else { return false }
        // The first two weeks of an average jump around too much to be a peak.
        let past = (0..<42).map { day - $0 }.filter { historyDays($0) > 14 && index($0) >= 0 }.compactMap { averages[index($0)] }
        guard let top = past.max(), current >= 0.85 * top else { return false }
        guard let week = UsualRecovery.mean(ending: day, days: 7, needed: 4, recovery) else { return true }
        return week >= UsualRecovery.value(before: day, recovery)
    }

    /// A big ratio on a small base is a comeback, not overload.
    private func isModest(_ day: DayKey, week: Double, gauge: LoadGauge) -> Bool {
        switch gauge {
        case .cardio: week <= LoadEngine.modestCardioWeek
        case .muscular(let highestSets, let ceiling): highestSets[day].map { $0 <= ceiling } ?? false
        }
    }
}
