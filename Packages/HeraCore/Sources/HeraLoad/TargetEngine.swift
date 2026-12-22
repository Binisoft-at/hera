import Foundation
import HeraBase

/// Today's strain target as a range. Fixed once the morning's Recovery is there; it doesn't move during the day.
public struct StrainTarget: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable { case below, onTarget, above }

    /// Load points.
    public var lowPoints: Double
    public var highPoints: Double
    public var mode: DayMode
    /// False when there was no Recovery this morning.
    public var usesRecovery: Bool
    /// Still a general value because fewer than 14 days are known.
    public var isStarter: Bool

    public init(lowPoints: Double, highPoints: Double, mode: DayMode = .normal, usesRecovery: Bool = true, isStarter: Bool = false) {
        self.lowPoints = lowPoints
        self.highPoints = highPoints
        self.mode = mode
        self.usesRecovery = usesRecovery
        self.isStarter = isStarter
    }

    /// The range as strain, 0…100.
    public var low: Double { StrainEngine.strain(points: lowPoints) }
    public var high: Double { StrainEngine.strain(points: highPoints) }

    /// On sick days the target rests: show the light range, but don't judge the day.
    public var isPaused: Bool { mode == .sick }

    public func state(points: Double) -> State {
        points < lowPoints ? .below : points > highPoints ? .above : .onTarget
    }

    /// For the Journal, on a finished day. nil when the day can't be judged: no Recovery, a rest day or a sick day.
    public func isExceeded(points: Double) -> Bool? {
        guard usesRecovery, mode == .normal || mode == .travel else { return nil }
        // 5 % grace, so a rounding difference isn't an entry.
        return points > 1.05 * highPoints
    }

    /// Minutes in the middle of zone 2 until the range is reached. nil when it already is.
    public func minutesToReach(points: Double, sex: BiologicalSex?) -> Double? {
        guard points < lowPoints else { return nil }
        return (lowPoints - points) / LoadCurve(sex: sex).pointsPerMinute(at: 0.5)
    }
}

/// Builds the target on the usual training day, not on the average day: who trains four days and rests three would
/// otherwise be above target on every training day.
public enum TargetEngine {
    /// 125 points a week, the WHO minimum.
    static let smallestDay = 18.0
    /// 30 minutes of moderate activity.
    static let smallestTrainingDay = 25.0
    /// About 40 minutes of moderate activity, until 14 days are known.
    static let starterTrainingDay = 35.0
    static let daysNeeded = 14

    /// `loads`: load points per known day (`loadSeries` of `[StrainDay]`). `recovery`: Recovery per day, today included.
    public static func target(for day: DayKey, loads: [DayKey: Double], recovery: [DayKey: Double], mode: DayMode) -> StrainTarget {
        let history = (day - 1).lastDays(LoadEngine.longestMemory).map { day in loads[day].flatMap { $0 >= 0 && $0.isFinite ? $0 : nil } }
        let average = LoadEngine.average(history) ?? 0
        let today = recovery[day].flatMap { $0 >= 0 && $0 <= 100 ? $0 : nil }
        let lastSix = history.suffix(6).compactMap { $0 }.reduce(0, +)
        var target = range(trainingDay: usualTrainingDay(history), average: average, recovery: today,
                           usualRecovery: UsualRecovery.value(before: day, recovery), lastSixDays: lastSix, mode: mode)
        target.isStarter = history.suffix(42).compactMap { $0 }.count < daysNeeded
        return target
    }

    /// Median of the days that were clearly training, among the last 42.
    static func usualTrainingDay(_ history: [Double?]) -> Double {
        let known = history.suffix(42).compactMap { $0 }
        guard known.count >= daysNeeded else { return starterTrainingDay }
        let threshold = max(LoadEngine.average(history) ?? 0, smallestDay)
        let training = known.filter { $0 >= threshold }
        guard training.count >= 3, let median = Stats.median(training) else { return smallestTrainingDay }
        return max(median, smallestTrainingDay)
    }

    /// An average recovery gives half to a full training day, a very good one up to 1.4 of it, a very low one light movement.
    static func range(trainingDay: Double, average: Double, recovery: Double?, usualRecovery: Double, lastSixDays: Double,
                      mode: DayMode) -> StrainTarget {
        let light = 0.3 * trainingDay
        if mode == .rest || mode == .sick {
            return StrainTarget(lowPoints: 0, highPoints: light, mode: mode, usesRecovery: recovery != nil)
        }
        let difference = recovery.map { $0 - usualRecovery } ?? 0
        let upper = Stats.clamp(1 + 1.4 * difference / 100, 0.4, 1.4)
        var high = trainingDay * upper
        var low = trainingDay * Stats.clamp(upper - 0.5, 0, 0.9)
        // The week as a whole stays within 1.3 of the usual one.
        let room = LoadEngine.highRatio * 7 * max(average, smallestDay) - lastSixDays
        if room < high {
            high = max(room, light)
            low = Stats.clamp(low, 0, max(0, high - light))
        }
        // On the road a quiet day is no miss; the upper end still tells what is usual.
        if mode == .travel { low = 0 }
        return StrainTarget(lowPoints: low, highPoints: high, mode: mode, usesRecovery: recovery != nil)
    }
}
