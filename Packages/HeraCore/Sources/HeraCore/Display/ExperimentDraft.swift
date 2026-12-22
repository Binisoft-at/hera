import Foundation
import HeraBase
import HeraJournal
import HeraPrograms

/// An experiment while it is being planned.
public struct ExperimentDraft: Equatable, Sendable {
    /// nil until a question was chosen.
    public private(set) var factor: JournalFactor?
    public var change = ExperimentChange.include
    public var outcome = MetricID.recovery
    public var design = ExperimentDesign.beforeAfter
    /// Days on each side.
    public var length = JournalExperiment.usualLength
    /// First day of the experiment, or of the change when the days before already count as the usual ones.
    public var start: DayKey
    public var usesPastDays = false
    /// Empty: a question is written from the choices.
    public var question = ""
    /// A remark of whoever wrote the plan.
    public private(set) var text = ""
    public private(set) var program: String?
    /// The two sides of an imported plan can differ.
    private var sides: (usual: Int, changed: Int)?

    public static func == (a: ExperimentDraft, b: ExperimentDraft) -> Bool {
        a.factor == b.factor && a.change == b.change && a.outcome == b.outcome && a.design == b.design && a.length == b.length && a.start == b.start
            && a.usesPastDays == b.usesPastDays && a.question == b.question && a.text == b.text && a.program == b.program
            && a.usualDays == b.usualDays && a.changedDays == b.changedDays
    }

    // MARK: Where it starts

    private static let newPrefix = "new."

    /// The key that opens the editor with a question already chosen.
    public static func key(factor id: String) -> String { newPrefix + id }

    /// An empty plan that begins tomorrow.
    public init(today: DayKey) { start = today + 1 }

    /// Understands the keys of `ideas` and `key(factor:)`. nil for anything else.
    public init?(key: String?, factors: FactorBook, today: DayKey) {
        self.init(today: today)
        guard let key else { return }
        if key.hasPrefix(Self.newPrefix) {
            guard let factor = factors[String(key.dropFirst(Self.newPrefix.count))] else { return nil }
            choose(factor)
        } else if let idea = ExperimentPlan.ideas(factors: factors, smokes: true).first(where: { $0.key == key }), let factor = factors[idea.factor] {
            choose(factor)
            change = idea.change
            outcome = idea.outcome
        } else {
            return nil
        }
    }

    /// A stored plan. `start`: its first day, when it has one.
    public init(_ plan: ExperimentPlan, start: DayKey?, factors: FactorBook, today: DayKey) {
        self.init(today: today)
        factor = factors.factor(named: plan.factor)
        change = plan.change
        outcome = plan.outcome
        design = plan.design
        length = plan.testDays
        if plan.baselineDays != plan.testDays { sides = (plan.baselineDays, plan.testDays) }
        self.start = start ?? plan.start.firstDay(from: today)
        question = plan.question
        if let suggestion, suggestion == plan.question { question = "" }
        text = plan.text
        program = plan.program
    }

    // MARK: Choices

    public mutating func choose(_ new: JournalFactor) {
        guard new.id != factor?.id else { return }
        factor = new
        if let first = ExperimentPlan.changes(for: new).first { change = first }
        if !outcomes.contains(outcome), let first = outcomes.first { outcome = first }
        question = ""
    }

    public mutating func choose(length new: Int) {
        length = new
        sides = nil
    }

    public var changes: [ExperimentChange] { factor.map(ExperimentPlan.changes(for:)) ?? [] }

    /// Numbers that can be compared. What the question itself is made of would only compare it with itself.
    public var outcomes: [MetricID] {
        let excluded = Set(factor?.excludedOutcomes ?? [])
        return JournalOutcome.all.map(\.metric).filter { !excluded.contains($0) }
    }

    /// The limits to choose from for "at least" and "at most".
    public var limits: ClosedRange<Double>? {
        switch factor?.answer {
        case .amount(_, let step, _, let maximum, _)?: step...max(step, maximum)
        case .scale(let low, let high)?: Double(low)...Double(max(low, high))
        default: nil
        }
    }

    public var limitStep: Double {
        if case .amount(_, let step, _, _, _)? = factor?.answer, step > 0 { step } else { 1 }
    }

    // MARK: Result

    public var usualDays: Int { sides?.usual ?? length }
    public var changedDays: Int { sides?.changed ?? length }
    public var isComplete: Bool { factor != nil && outcomes.contains(outcome) }
    public var countsPastDays: Bool { usesPastDays && design == .beforeAfter }

    /// The first day that is compared.
    public var firstDay: DayKey { countsPastDays ? start - usualDays : start }

    /// "Without alcohol: what changes in Recovery?"
    public var suggestion: String? {
        factor.map { ExperimentText.question(change.goal, $0, metric: outcome) }
    }

    public func plan(key: String) -> ExperimentPlan? {
        guard let factor, isComplete else { return nil }
        let own = question.trimmingCharacters(in: .whitespacesAndNewlines)
        return ExperimentPlan(key: key, question: own.isEmpty ? suggestion ?? factor.title.text : own, text: text, factor: factor.id, change: change,
                              outcome: outcome, design: design, baselineDays: usualDays, testDays: changedDays, start: .date(firstDay), program: program)
    }
}

public extension ExperimentChange {
    /// The same kind of change, whatever its limit is.
    func isSameKind(as other: ExperimentChange) -> Bool {
        switch (self, other) {
        case (.include, .include), (.avoid, .avoid), (.atLeast, .atLeast), (.atMost, .atMost), (.notAfter, .notAfter): true
        default: false
        }
    }

    /// The limit of "at least" and "at most".
    var limit: Double? {
        get {
            switch self {
            case .atLeast(let limit), .atMost(let limit): limit
            case .include, .avoid, .notAfter: nil
            }
        }
        set {
            guard let newValue else { return }
            switch self {
            case .atLeast: self = .atLeast(newValue)
            case .atMost: self = .atMost(newValue)
            case .include, .avoid, .notAfter: break
            }
        }
    }
}
