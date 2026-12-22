import Foundation
import HeraBase
import HeraJournal
import HeraPrograms

// Imported files speak in keys and codes; these turn them into what the journal works with.

/// The journal's questions, built-in and own, with a lookup that also understands how a file names them.
public struct FactorBook: Sendable {
    public let custom: [JournalFactor]
    public let all: [JournalFactor]
    private let names: [String: String]
    private let byID: [String: JournalFactor]

    public init(custom: [JournalFactor] = []) {
        self.custom = custom
        all = JournalCatalog.factors(with: custom)
        byID = Dictionary(all.map { ($0.id, $0) }) { _, new in new }
        var names: [String: String] = [:]
        // Own words win over built-in ones, ids win over titles.
        for factor in all where !factor.isCustom {
            for name in [factor.title.en, factor.title.de] { names[JournalFactor.slug(name)] = factor.id }
        }
        for factor in custom { names[JournalFactor.slug(factor.title.en)] = factor.id }
        for factor in all { names[JournalFactor.slug(factor.id)] = factor.id }
        for factor in custom { names[Self.key(of: factor.id)] = factor.id }
        self.names = names
    }

    /// With the questions of a file. A question that was already here is asked as the file says, and so are its answers in the file.
    public func adding(_ questions: [JournalFactor]) -> FactorBook {
        FactorBook(custom: custom.filter { own in !questions.contains { $0.id == own.id } } + questions)
    }

    public subscript(id: String) -> JournalFactor? { byID[id] }

    /// "alcohol", "Alkohol", "gruener-tee" → the factor.
    public func factor(named name: String) -> JournalFactor? { byID[name] ?? names[JournalFactor.slug(name)].flatMap { byID[$0] } }

    /// The key an imported own factor had in its file.
    static func key(of id: String) -> String { id.hasPrefix("custom.") ? String(id.dropFirst(7)) : id }
}

public extension FactorPlan {
    /// The journal question this row describes. The same key always gives the same question.
    var journalFactor: JournalFactor {
        let answer: JournalAnswerType
        switch kind {
        case .toggle: answer = .yesNo
        case .time: answer = .time
        case .number:
            let word = unit.isEmpty ? tr("times", "Mal") : unit
            let top = high ?? 10_000
            let step: Double = top <= 10 ? 0.5 : top <= 50 ? 1 : top <= 500 ? 5 : 50
            answer = .amount(unit: JournalUnit(LocalText(word, word)), step: step, start: max(low ?? 0, step), maximum: top, effectStep: step)
        case .scale: answer = .scale(low: Int(low ?? 1), high: max(Int(low ?? 1) + 1, Int(high ?? 5)))
        }
        var factor = JournalFactor.custom(key, answer: answer, slot: isNight ? .nighttime : .daytime)
        factor.title = LocalText(title.isEmpty ? key : title, title.isEmpty ? key : title)
        if !text.isEmpty { factor.note = LocalText(text, text) }
        return factor
    }

    /// An own question in the words of the file format, to take it along and to compare it with a new file.
    init(_ factor: JournalFactor) {
        var kind = FactorKind.toggle, unit = "", low: Double?, high: Double?
        switch factor.answer {
        case .yesNo: break
        case .time: kind = .time
        case .amount(let word, _, let start, let maximum, _): (kind, unit, low, high) = (.number, word.plural.text, start, maximum)
        case .scale(let from, let to): (kind, low, high) = (.scale, Double(from), Double(to))
        }
        self.init(key: FactorBook.key(of: factor.id), title: factor.title.text, text: factor.note?.text ?? "", kind: kind, unit: unit, low: low, high: high,
                  isNight: factor.slot == .nighttime)
    }
}

public extension PlanAnswer {
    /// The answer in the way the factor is asked. nil when it doesn't fit.
    func value(for factor: JournalFactor) -> JournalValue? {
        let value: JournalValue?
        switch (self, factor.answer) {
        case (.yes, .amount(_, _, let start, _, _)): value = .amount(start)
        case (.yes, _): value = .yes
        case (.no, _): value = .no
        case (.number(let number), .yesNo): value = number > 0 ? .yes : .no
        case (.number(let number), .amount): value = .amount(number)
        case (.number(let number), .scale): value = .scale(Int(number.rounded()))
        case (.number, .time): value = nil
        case (.word(let word), .time): value = ClockTime(word).map(JournalValue.time)
        case (.word, _): value = nil
        }
        return value.flatMap(factor.cleaned)
    }
}

/// The journal's synced records hold one number per answer, so no schema change is ever needed for a new kind of question.
public extension JournalFactor {
    /// Yes 1, no 0, amounts and steps as they are, times in minutes, "didn't happen" for a time −1.
    func stored(_ value: JournalValue) -> Double? {
        switch cleaned(value) {
        case .yes: 1
        case .no: answer == .time ? -1 : 0
        case .amount(let number): number
        case .scale(let step): Double(step)
        case .time(let time): Double(time.minutes)
        case nil: nil
        }
    }

    func value(stored number: Double) -> JournalValue? {
        guard number.isFinite else { return nil }
        let value: JournalValue
        switch answer {
        case .yesNo: value = number >= 0.5 ? .yes : .no
        case .amount: value = .amount(number)
        case .scale: value = .scale(Int(number.rounded()))
        case .time: value = number < 0 ? .no : .time(ClockTime(minutes: Int(number)))
        }
        return cleaned(value)
    }
}

public extension ExperimentPlan {
    /// The journal's experiment for a chosen first day. nil when the factor isn't known.
    func experiment(startingOn day: DayKey, factors: FactorBook) -> JournalExperiment? {
        guard let factor = factors.factor(named: factor) else { return nil }
        let goal: ExperimentGoal = switch change {
        case .include: .include
        case .avoid: .avoid
        case .atLeast(let limit): .atLeast(limit)
        case .atMost(let limit): .atMost(limit)
        case .notAfter(let time): .notAfter(time)
        }
        let design: JournalExperiment.Design = switch self.design {
        case .beforeAfter: .beforeAfter(usualDays: baselineDays, changedDays: testDays)
        case .alternate: .coinFlip(days: baselineDays + testDays, seed: seed)
        }
        return JournalExperiment(id: key, factorID: factor.id, goal: goal, design: design, firstDay: day, outcomes: [outcome])
    }
}
