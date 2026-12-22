import Foundation

/// How far one screen of the questionnaire is.
public struct QuestionBlockState: Equatable, Identifiable, Sendable {
    public var block: BioQuestionBlock
    public var answered: Int
    public var total: Int
    /// Answers older than six months: "Still true?"
    public var due: [BioQuestionID]
    /// What was answered, in a line.
    public var summary: String?

    public var id: String { block.id }
    public var isDone: Bool { answered == total && due.isEmpty }
}

public extension BioQuestionnaire {
    /// Only the questions this person sees count.
    func state(of block: BioQuestionBlock, _ answers: BioAnswers, on day: DayKey) -> QuestionBlockState {
        let shown = questions(in: block.id, for: answers), ids = Set(shown.map(\.id))
        return QuestionBlockState(block: block, answered: shown.count { answers[$0.id] != nil }, total: shown.count,
                                  due: due(answers, on: day).filter(ids.contains), summary: summary(of: block, answers))
    }

    func states(_ answers: BioAnswers, on day: DayKey) -> [QuestionBlockState] { blocks.map { state(of: $0, answers, on: day) } }

    /// The first screen with something open. nil when everything is answered and fresh.
    func firstOpen(_ answers: BioAnswers, on day: DayKey) -> Int? { states(answers, on: day).firstIndex { !$0.isDone } }
}

public extension BioAnswers {
    /// A tap on an option. "None of these" clears the others and the other way round; a second tap takes the answer back.
    mutating func toggle(_ option: String, in question: BioQuestion, on day: DayKey) {
        let chosen = self[question.id]?.choices ?? []
        guard question.kind == .multiple else {
            self[question.id] = chosen == [option] ? nil : .choice(option, on: day)
            return
        }
        let exclusive = Set((question.options ?? []).filter { $0.isExclusive == true }.map(\.id))
        var next = chosen
        if chosen.contains(option) {
            next.removeAll { $0 == option }
        } else if exclusive.contains(option) {
            next = [option]
        } else {
            next = chosen.filter { !exclusive.contains($0) } + [option]
        }
        self[question.id] = next.isEmpty ? nil : .choices(next, on: day)
    }

    /// True when the person really answered something, not only what Apple Health filled in or the settings ask as well.
    var hasOwnAnswers: Bool { values.keys.contains { ![.birthDay, .sex, .height, .weight, .waist, .pregnant].contains($0) } }
}

public extension BioQuestion {
    /// The scale of a question about a number, with a friendly place to start.
    var scale: NumberScale? {
        guard kind == .number, let input else { return nil }
        let start: Double = switch id {
        case .height: 170
        case .weight: 70
        case .waist: 85
        case .yearsSmoked: 10
        case .strengthMinutes: 45
        case .motherAge, .fatherAge: 75
        case .alcoholDays: 1
        default: 0
        }
        return NumberScale(input.low...input.high, step: input.step, start: min(max(start, input.low), input.high))
    }
}
