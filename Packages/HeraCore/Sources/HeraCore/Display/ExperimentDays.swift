import Foundation
import HeraBase
import HeraJournal
import HeraPrograms

/// One day of an experiment, for the row of little squares.
public struct ExperimentDay: Equatable, Identifiable, Sendable {
    public enum State: Equatable, Sendable {
        /// A day as usual.
        case usual
        case kept, broken
        /// The day is over and the question has no answer.
        case unanswered
        case ahead
    }

    public var day: DayKey
    public var isChanged: Bool
    public var state: State

    public var id: DayKey { day }

    public init(day: DayKey, isChanged: Bool, state: State) {
        self.day = day
        self.isChanged = isChanged
        self.state = state
    }
}

public extension JournalExperiment {
    func days(factor: JournalFactor, answers: JournalBook, today: DayKey) -> [ExperimentDay] {
        guard totalDays > 0, lastDay >= firstDay else { return [] }
        return DayKey.range(firstDay, lastDay).map { day in
            var isChanged = false
            if case .changed = phase(on: day) { isChanged = true }
            guard day <= today else { return ExperimentDay(day: day, isChanged: isChanged, state: .ahead) }
            guard isChanged else { return ExperimentDay(day: day, isChanged: false, state: .usual) }
            switch answers.answer(factor.id, on: day).flatMap({ goal.isKept($0.value, by: factor) }) {
            case true?: return ExperimentDay(day: day, isChanged: true, state: .kept)
            case false?: return ExperimentDay(day: day, isChanged: true, state: .broken)
            case nil: return ExperimentDay(day: day, isChanged: true, state: day == today ? .ahead : .unanswered)
            }
        }
    }

    /// Running on that day, as usual or with the change.
    func isRunning(on day: DayKey) -> Bool {
        switch phase(on: day) {
        case .asUsual, .changed: true
        case .notStarted, .finished: false
        }
    }

    /// Share of the plan that is over, 0…1.
    func progress(on day: DayKey) -> Double {
        guard totalDays > 0, day > firstDay else { return 0 }
        return min(1, Double(day - firstDay) / Double(max(1, lastDay - firstDay + 1)))
    }
}

public extension ExperimentText {
    /// What to do on that day: "Without alcohol", or simply nothing new.
    static func instruction(_ experiment: JournalExperiment, _ factor: JournalFactor, on day: DayKey) -> String {
        switch experiment.phase(on: day) {
        case .changed: goal(experiment.goal, factor)
        case .asUsual: tr("Live as usual and answer the question", "Leb wie gewohnt und beantworte die Frage")
        case .notStarted, .finished: status(experiment, today: day)
        }
    }

    /// A question that fits every factor and metric: "Without alcohol: what changes in Recovery?"
    static func question(_ goal: ExperimentGoal, _ factor: JournalFactor, metric: MetricID) -> String {
        let start = self.goal(goal, factor)
        // "Water: at least 2,500 ml" already has a colon.
        guard start.contains(": ") else {
            return tr("\(start): what changes in \(metric.title)?", "\(start): Was ändert sich bei „\(metric.title)“?")
        }
        return tr("\(start), what changes in \(metric.title)?", "\(start), was ändert sich bei „\(metric.title)“?")
    }
}

public extension ExperimentChange {
    init(_ goal: ExperimentGoal) {
        self = switch goal {
        case .avoid: .avoid
        case .include: .include
        case .atLeast(let limit): .atLeast(limit)
        case .atMost(let limit): .atMost(limit)
        case .notAfter(let time): .notAfter(time)
        }
    }

    var goal: ExperimentGoal {
        switch self {
        case .include: .include
        case .avoid: .avoid
        case .atLeast(let limit): .atLeast(limit)
        case .atMost(let limit): .atMost(limit)
        case .notAfter(let time): .notAfter(time)
        }
    }
}

public extension ExperimentPlan {
    /// Days per side to choose from. Fewer than ten can't answer anything (`InsightSettings.daysForClaim`).
    static let lengths = [10, 14, 21, 28]

    /// The ready-made ideas, as plans that can still be changed. `smokes`: "without cigarettes" is only for people who smoke;
    /// everybody else would wonder what Hera thinks of them.
    static func ideas(factors: FactorBook, smokes: Bool) -> [ExperimentPlan] {
        JournalExperiment.suggestions(startingOn: DayKey(number: 0)).compactMap { idea in
            guard smokes || idea.factorID != smokingFactor else { return nil }
            guard let factor = factors[idea.factorID], let metric = idea.outcomes.first else { return nil }
            return ExperimentPlan(key: idea.id, question: ExperimentText.question(idea.goal, factor, metric: metric), factor: factor.id,
                                  change: ExperimentChange(idea.goal), outcome: metric, baselineDays: JournalExperiment.usualLength,
                                  testDays: JournalExperiment.usualLength)
        }
    }

    static let smokingFactor = "cigarettes"
    /// Opens the editor with "without cigarettes" filled in, see `ExperimentDraft(key:)`.
    static let smokeFreeKey = "idea." + smokingFactor

    /// The changes that make sense for a kind of question, the most common one first.
    static func changes(for factor: JournalFactor) -> [ExperimentChange] {
        switch factor.answer {
        case .yesNo: [.include, .avoid]
        case .amount(_, let step, let start, _, _): [.atMost(max(start - step, 0)), .atLeast(start), .avoid]
        case .scale(let low, let high):
            [.atMost(Double((low + high) / 2)), .atLeast(Double((low + high + 1) / 2))]
        case .time: [.notAfter(factor.suggestedTime), .avoid]
        }
    }

    /// A key nobody uses yet.
    static func newKey(factor: String, on day: DayKey, taken: Set<String>) -> String {
        let base = "test-\(JournalFactor.slug(factor))-\(day.text)"
        var key = base, number = 2
        while taken.contains(key) {
            key = "\(base)-\(number)"
            number += 1
        }
        return key
    }

    /// The plan as it was really carried out when the person ends it after `day`. nil when there is no day with the change yet, so
    /// nothing could be compared.
    func ended(after day: DayKey, startedOn start: DayKey) -> ExperimentPlan? {
        let done = day - start + 1
        guard done < baselineDays + testDays else { return self }
        var copy = self
        switch design {
        case .beforeAfter:
            guard done > baselineDays else { return nil }
            copy.testDays = done - baselineDays
        case .alternate:
            guard done >= 2 else { return nil }
            copy.baselineDays = done / 2
            copy.testDays = done - done / 2
        }
        return copy
    }
}

/// Whether the days before the start can already count as the usual days, so the change can begin at once.
public struct ExperimentBaseline: Equatable, Sendable {
    public var days: Int
    public var answered: Int
    /// Days that already fitted the goal.
    public var kept: Int

    public init(_ goal: ExperimentGoal, factor: JournalFactor, answers: JournalBook, before start: DayKey, days: Int) {
        let results = (1...max(1, days)).compactMap { answers.answer(factor.id, on: start - $0) }.compactMap { goal.isKept($0.value, by: factor) }
        self.days = days
        answered = results.count
        kept = results.count { $0 }
    }

    /// The same shares as for the result (`ExperimentAdherence`).
    private var adherence: ExperimentAdherence {
        ExperimentAdherence(days: 0, kept: 0, broken: 0, usualAnswered: answered, usualKept: kept, usualDays: days)
    }

    /// Answered on 7 of 10 days, and enough of them for a comparison.
    public var isUsable: Bool { answered >= InsightSettings.daysForClaim && adherence.isUsualKnown }
    /// The person mostly did it already: then there is hardly a difference to find. One answer alone doesn't show that.
    public var isAlike: Bool { adherence.isUsualAlike }
}
