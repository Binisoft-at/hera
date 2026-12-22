import Foundation
import HeraBase

/// What the person tries to do on the days with the change.
public enum ExperimentGoal: Codable, Equatable, Hashable, Sendable {
    /// Not at all: "without alcohol".
    case avoid
    /// At all: "with magnesium".
    case include
    case atLeast(Double)
    case atMost(Double)
    /// For times: "no caffeine after 12:00". A day without any also counts.
    case notAfter(ClockTime)

    /// Whether an answer fits the goal. nil when the answer can't say.
    public func isKept(_ value: JournalValue, by factor: JournalFactor) -> Bool? {
        guard let value = factor.cleaned(value) else { return nil }
        switch self {
        case .avoid, .include:
            let happened: Bool
            switch value {
            case .yes, .time: happened = true
            case .no: happened = false
            case .amount(let number): happened = number > 0
            case .scale(let step): happened = step > 0
            }
            return happened == (self == .include)
        case .atLeast(let limit): return factor.number(value).map { $0 >= limit }
        case .atMost(let limit): return factor.number(value).map { $0 <= limit }
        case .notAfter(let limit):
            switch value {
            case .no: return true
            case .time(let time): return time.minutesOfJournalDay <= limit.minutesOfJournalDay
            default: return nil
            }
        }
    }
}

/// A question to oneself: change one thing for a while, then compare. Codes and numbers only.
public struct JournalExperiment: Codable, Equatable, Identifiable, Sendable {
    public enum Design: Codable, Equatable, Sendable {
        /// Some days as usual, then the same number of days with the change. Easy to do, but anything else that changed at the
        /// same time is in the result as well.
        case beforeAfter(usualDays: Int, changedDays: Int)
        /// Pairs of days; a coin decides which day of each pair gets the change. Harder to do, but fair: weekends and
        /// everything else fall on both sides by chance.
        case coinFlip(days: Int, seed: UInt64)
    }

    public enum Phase: Equatable, Sendable {
        case notStarted(daysUntil: Int)
        /// Live as usual. `day` counts from 1.
        case asUsual(day: Int, of: Int)
        /// With the change.
        case changed(day: Int, of: Int)
        case finished
    }

    public var id: String
    public var factorID: String
    public var goal: ExperimentGoal
    public var design: Design
    public var firstDay: DayKey
    /// The numbers to compare; the first is the main one. Two or three at most, each further one makes the test stricter.
    public var outcomes: [MetricID]
    /// Last day that counts, when the person ended it early.
    public var stoppedAfter: DayKey?

    /// Two full weeks per phase: every weekday twice, and enough days left when a few are missing.
    public static let usualLength = 14

    public init(id: String, factorID: String, goal: ExperimentGoal,
                design: Design = .beforeAfter(usualDays: JournalExperiment.usualLength, changedDays: JournalExperiment.usualLength),
                firstDay: DayKey, outcomes: [MetricID], stoppedAfter: DayKey? = nil) {
        self.id = id
        self.factorID = factorID
        self.goal = goal
        self.design = design
        self.firstDay = firstDay
        self.outcomes = outcomes
        self.stoppedAfter = stoppedAfter
    }

    /// Starts the change on `day` and takes the days before it as the usual phase, when they are already recorded.
    public static func startingChange(on day: DayKey, id: String, factorID: String, goal: ExperimentGoal, outcomes: [MetricID],
                                      days: Int = JournalExperiment.usualLength) -> JournalExperiment {
        JournalExperiment(id: id, factorID: factorID, goal: goal, design: .beforeAfter(usualDays: days, changedDays: days),
                          firstDay: day - limited(days), outcomes: outcomes)
    }

    /// Longest plan that is still an experiment and not a new habit. Keeps imported nonsense from filling memory.
    private static let maximumDays = 366

    public var totalDays: Int {
        switch design {
        case .beforeAfter(let usual, let changed): Self.limited(usual) + Self.limited(changed)
        case .coinFlip(let days, _): Self.limited(days) / 2 * 2
        }
    }

    private static func limited(_ days: Int) -> Int { min(max(days, 0), maximumDays) }

    public var lastDay: DayKey {
        let planned = firstDay + (totalDays - 1)
        return stoppedAfter.map { min($0, planned) } ?? planned
    }

    /// Outcomes that need the whole next day (Stress) are complete one day after the last night.
    public var resultDay: DayKey {
        lastDay + (outcomes.contains { JournalOutcome.of($0)?.moment == .nextDay } ? 2 : 1)
    }

    /// For every planned day: does it get the change?
    var schedule: [Bool] {
        switch design {
        case .beforeAfter(let usual, _):
            return (0..<totalDays).map { $0 >= Self.limited(usual) }
        case .coinFlip(_, let seed):
            var generator = SeededGenerator(seed: seed)
            return (0..<totalDays / 2).flatMap { _ in generator.below(2) == 0 ? [true, false] : [false, true] }
        }
    }

    /// One part of a bar: the days of a phase, and how many of them have begun.
    public struct PhaseShare: Equatable, Sendable {
        public var isChanged: Bool
        public var days: Int
        public var begun: Int
    }

    /// The phases one after the other, so a bar says the same as "Day 6 of 14, with the change". With a coin there is only one.
    public func phaseShares(on day: DayKey) -> [PhaseShare] {
        let begun = max(0, min(day, lastDay) - firstDay + 1)
        guard case .beforeAfter(let usual, _) = design else { return [PhaseShare(isChanged: true, days: totalDays, begun: min(begun, totalDays))] }
        let before = Self.limited(usual), after = totalDays - before
        return [PhaseShare(isChanged: false, days: before, begun: min(begun, before)), PhaseShare(isChanged: true, days: after, begun: min(max(0, begun - before), after))]
            .filter { $0.days > 0 }
    }

    public func phase(on day: DayKey) -> Phase {
        guard day >= firstDay else { return .notStarted(daysUntil: firstDay - day) }
        let index = day - firstDay
        let schedule = schedule
        guard day <= lastDay, schedule.indices.contains(index) else { return .finished }
        if case .beforeAfter(let usual, _) = design {
            let usual = Self.limited(usual)
            return index < usual ? .asUsual(day: index + 1, of: usual) : .changed(day: index - usual + 1, of: totalDays - usual)
        }
        return schedule[index] ? .changed(day: index + 1, of: totalDays) : .asUsual(day: index + 1, of: totalDays)
    }
}

/// How well the plan was kept, from the journal. A day without an answer is counted as such, not as kept or broken.
public struct ExperimentAdherence: Codable, Equatable, Sendable {
    /// Days with the change that are over.
    public var days: Int
    public var kept: Int
    public var broken: Int
    /// Days as usual with an answer, and how many of them already fitted the goal.
    public var usualAnswered: Int
    public var usualKept: Int
    /// All days as usual that are over.
    public var usualDays: Int

    /// - Parameter usualDays: nil when every one of them has an answer.
    public init(days: Int, kept: Int, broken: Int, usualAnswered: Int, usualKept: Int, usualDays: Int? = nil) {
        self.days = days
        self.kept = kept
        self.broken = broken
        self.usualAnswered = usualAnswered
        self.usualKept = usualKept
        self.usualDays = usualDays ?? usualAnswered
    }

    /// Answers on 7 of 10 usual days or more. Below that nobody knows how much really changed.
    public var isUsualKnown: Bool { usualDays > 0 && Double(usualAnswered) >= ExperimentEngine.neededShare * Double(usualDays) }
    /// Most usual days already fitted the goal.
    public var isUsualAlike: Bool { isUsualKnown && Double(usualKept) > ExperimentEngine.alikeShare * Double(usualAnswered) }

    public var unanswered: Int { days - kept - broken }
    /// 0…1. nil before the first day with the change is over.
    public var share: Double? { days > 0 ? Double(kept) / Double(days) : nil }
}

/// Why an experiment has no comparison.
public enum ExperimentProblem: String, Codable, Sendable {
    /// Still running. No looks in between: whoever looks every day and stops at the best moment finds something by chance.
    case notFinished
    /// The change was kept on too few days.
    case notKept
    /// Most usual days already fitted the goal.
    case phasesAlike
}

public struct ExperimentOutcome: Codable, Equatable, Identifiable, Sendable {
    public var metric: MetricID
    public var tier: InsightTier
    /// Comparable days with the change and as usual.
    public var daysChanged: Int
    public var daysUsual: Int
    public var averageChanged: Double?
    public var averageUsual: Double?
    /// Days with the change against days as usual. nil unless it was tested.
    public var estimate: InsightEstimate?
    public var adjustedFor: [InsightConfounder]

    public init(metric: MetricID, tier: InsightTier, daysChanged: Int, daysUsual: Int, averageChanged: Double? = nil,
                averageUsual: Double? = nil, estimate: InsightEstimate? = nil, adjustedFor: [InsightConfounder] = []) {
        self.metric = metric
        self.tier = tier
        self.daysChanged = daysChanged
        self.daysUsual = daysUsual
        self.averageChanged = averageChanged
        self.averageUsual = averageUsual
        self.estimate = estimate
        self.adjustedFor = adjustedFor
    }

    public var id: MetricID { metric }
}

public struct ExperimentResult: Codable, Equatable, Sendable {
    public static let engine = "experiment.v2"

    public var experimentID: String
    public var adherence: ExperimentAdherence
    public var problem: ExperimentProblem?
    /// In the order of the experiment. Empty while it is running.
    public var outcomes: [ExperimentOutcome]
    public var engine: String

    public init(experimentID: String, adherence: ExperimentAdherence, problem: ExperimentProblem? = nil,
                outcomes: [ExperimentOutcome] = [], engine: String = ExperimentResult.engine) {
        self.experimentID = experimentID
        self.adherence = adherence
        self.problem = problem
        self.outcomes = outcomes
        self.engine = engine
    }
}

/// Compares the two sides of an experiment with the same method as the insights.
public enum ExperimentEngine {
    /// Kept on 7 of 10 days or more, otherwise the two sides don't differ enough to compare (design choice).
    static let neededShare = 0.7
    /// More than half of the usual days already fitted the goal (design choice).
    static let alikeShare = 0.5
    /// Before and after is stricter than patterns, because no coin chose the days, and fits the 95 % interval shown with the result.
    /// In 4,000 simulations each of 14 + 14 days without any effect, 4 to 5 of 100 passed, and 7 to 8 when the number drifted for weeks.
    /// With only two known days before the experiment it was 3 to 4, and 11 to 16 with a drift.
    static let beforeAfterRate = 0.05
    /// Days before the experiment that show how much a number drifts by itself. With them, a real change is found more often and a
    /// drift is taken for one less often, so `values` should reach back this far.
    public static let noiseDays = 90
    /// With fewer known days than this before the experiment, the usual carry-over is assumed instead (design choice).
    static let enoughNoiseDays = 30

    public static func result(_ experiment: JournalExperiment, factor: JournalFactor, answers: JournalBook,
                              values: [MetricID: [DayKey: Double]], sickDays: Set<DayKey> = [], today: DayKey,
                              settings: InsightSettings = InsightSettings()) -> ExperimentResult {
        let schedule = experiment.schedule
        let count = min(schedule.count, max(0, experiment.lastDay - experiment.firstDay + 1))
        let adherence = adherence(experiment, schedule.prefix(count), factor, answers, today: today)
        var result = ExperimentResult(experimentID: experiment.id, adherence: adherence)
        if today < experiment.resultDay {
            result.problem = .notFinished
            return result
        }
        if adherence.share ?? 0 < neededShare {
            result.problem = .notKept
        } else if adherence.isUsualAlike {
            result.problem = .phasesAlike
        }

        let sick = sickDays.union(answers.sickDays(experiment.firstDay - noiseDays, experiment.firstDay + count))
        let table = DayTable(first: experiment.firstDay, count: count, today: today, values: values, sick: sick)
        let pastTable = DayTable(first: experiment.firstDay - noiseDays, count: noiseDays + count, today: today, values: values, sick: sick)
        let changed: [Double?] = schedule.prefix(count).map { $0 ? 1 : 0 }
        var seen: Set<MetricID> = []
        let outcomes = experiment.outcomes.filter { seen.insert($0).inserted && !factor.excludedOutcomes.contains($0) }
            .compactMap(JournalOutcome.of)
        var comparisons = outcomes.map { outcome in
            compare(experiment, factor, outcome, changed, table, pastTable, mayTest: result.problem == nil, settings)
        }
        // One correction over the numbers of this experiment.
        let tested = comparisons.indices.filter { comparisons[$0].estimate != nil }
        let rates = InsightMath.falseDiscoveryRates(tested.compactMap { comparisons[$0].estimate?.pValue })
        for (index, rate) in zip(tested, rates) {
            comparisons[index].estimate?.falseDiscoveryRate = rate
            guard let estimate = comparisons[index].estimate, let outcome = JournalOutcome.of(comparisons[index].metric) else { continue }
            comparisons[index].tier = tier(estimate, outcome, experiment.design)
        }
        result.outcomes = comparisons
        return result
    }

    /// Before and after is never a "consistent pattern": two stretches of time can differ for many reasons, and only the coin
    /// takes them away (sleep research, 11.6).
    private static func tier(_ estimate: InsightEstimate, _ outcome: JournalOutcome, _ design: JournalExperiment.Design) -> InsightTier {
        let tier = estimate.tier(outcome)
        guard case .beforeAfter = design, tier.isFinding else { return tier }
        return estimate.falseDiscoveryRate < beforeAfterRate ? .likely : .noClearLink
    }

    private static func adherence(_ experiment: JournalExperiment, _ schedule: ArraySlice<Bool>, _ factor: JournalFactor,
                                  _ answers: JournalBook, today: DayKey) -> ExperimentAdherence {
        var result = ExperimentAdherence(days: 0, kept: 0, broken: 0, usualAnswered: 0, usualKept: 0, usualDays: 0)
        for (index, isChanged) in schedule.enumerated() {
            let day = experiment.firstDay + index
            guard day < today else { break }
            let kept = answers.answer(factor.id, on: day).flatMap { experiment.goal.isKept($0.value, by: factor) }
            if isChanged {
                result.days += 1
                if kept == true { result.kept += 1 }
                if kept == false { result.broken += 1 }
            } else {
                result.usualDays += 1
                if kept != nil { result.usualAnswered += 1 }
                if kept == true { result.usualKept += 1 }
            }
        }
        return result
    }

    /// All days of both sides count, also those on which the plan wasn't kept: leaving out bad days would flatter the result.
    private static func compare(_ experiment: JournalExperiment, _ factor: JournalFactor, _ outcome: JournalOutcome,
                                _ changed: [Double?], _ table: DayTable, _ pastTable: DayTable, mayTest: Bool,
                                _ settings: InsightSettings) -> ExperimentOutcome {
        let rows = ComparedRows(columns: [changed], outcome: outcome, table: table, includesSickDays: false)
        let x = rows.values(changed)
        let plain = outcome.isRelative ? rows.after.map { exp($0) } : rows.after
        let with = zip(plain, x).filter { $0.1 > 0 }.map(\.0), without = zip(plain, x).filter { $0.1 <= 0 }.map(\.0)
        let smaller = min(with.count, without.count)
        var result = ExperimentOutcome(metric: outcome.metric, tier: smaller < InsightSettings.daysForAverages ? .collecting : .early,
                                       daysChanged: with.count, daysUsual: without.count, averageChanged: Stats.mean(with),
                                       averageUsual: Stats.mean(without), estimate: nil, adjustedFor: [])
        guard mayTest, smaller >= InsightSettings.daysForClaim else { return result }

        // Before and after, a steady trend and the change itself look almost the same, and a lasting change is also part of the
        // day before. Taking either out would take most of the effect with it. The interval gets wider instead.
        var left: Set<InsightConfounder> = factor.isMovement ? [.strain] : []
        var pairs: [Range<Int>]?
        if case .beforeAfter = experiment.design { left.formUnion([.trend, .dayBefore]) } else { pairs = blocks(rows.days) }
        let confounders = rows.confounders(table, without: left)
        result.adjustedFor = confounders.map(\.name)
        guard var fit = AdjustedFit(x: x, y: rows.after, others: confounders.map(\.column)) else {
            result.tier = .notSeparable
            return result
        }
        if pairs == nil {
            let series = pastTable.series(outcome)
            if (0..<noiseDays).count(where: { series[$0] != nil }) >= enoughNoiseDays {
                let change = Array(repeating: 0, count: noiseDays) + changed
                fit = fit.allowing(for: DayNoise.measured(outcome, pastTable, without: left, change: change), days: rows.days)
            } else {
                fit = fit.allowingForCarryOver()
            }
        }
        let shuffles = Shuffles(rows: x.count, count: settings.shuffles, seed: settings.seed, blocks: pairs)
        let p = shuffles.pValue(fit)
        let stable: Bool? = pairs == nil ? isStable(x, rows.after) : nil
        result.estimate = InsightEstimate(fit, outcome: outcome, contrast: 1, pValue: p, rate: p, isStable: stable)
        return result
    }

    /// Rows of the same pair of days. A day whose partner is missing stays where it is.
    private static func blocks(_ days: [Int]) -> [Range<Int>] {
        var blocks: [Range<Int>] = []
        for (row, day) in days.enumerated() {
            if let last = blocks.last, days[last.lowerBound] / 2 == day / 2 {
                blocks[blocks.count - 1] = last.lowerBound..<row + 1
            } else {
                blocks.append(row..<row + 1)
            }
        }
        return blocks
    }

    /// Before/after: both halves of the changed days differ from the usual days in the same direction.
    private static func isStable(_ x: [Double], _ y: [Double]) -> Bool {
        let changed = zip(x, y).filter { $0.0 > 0 }.map(\.1), usual = zip(x, y).filter { $0.0 <= 0 }.map(\.1)
        let half = changed.count / 2
        guard let base = Stats.mean(usual), let early = Stats.mean(Array(changed.prefix(half))),
              let late = Stats.mean(Array(changed.dropFirst(half))) else { return false }
        return (early - base) * (late - base) > 0
    }
}
