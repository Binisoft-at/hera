import Foundation
import HeraBase

public struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, Sendable {
        case person, buddy
        /// Shown in the chat, but never sent to a model: errors and hints.
        case notice
    }

    /// What became of a change the person was asked about.
    public enum Outcome: String, Codable, Sendable {
        case done, declined, failed
    }

    public var id: UUID
    public var role: Role
    public var text: String
    public var date: Date
    /// Who wrote it. nil for the person.
    public var brain: BrainKind?
    /// The facts behind the answer as they were then, for the chips under it.
    public var facts: [BuddyFact]
    /// The name of the model behind the answer, as it was called then. nil for her own texts and for answers from before this was kept.
    public var model: String?
    /// Only on a notice that records a decision. It holds words and never the change itself, so nothing in a saved chat can be carried out.
    public var outcome: Outcome?

    public init(id: UUID = UUID(), role: Role, text: String, date: Date, brain: BrainKind? = nil, facts: [BuddyFact] = [], model: String? = nil,
                outcome: Outcome? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.date = date
        self.brain = brain
        self.facts = facts
        self.model = model
        self.outcome = outcome
    }
}

/// The visible chat. What a model gets of it is decided separately.
public struct BuddyChat: Codable, Equatable, Sendable {
    public private(set) var messages: [ChatMessage]

    public init(messages: [ChatMessage] = []) { self.messages = messages }

    public mutating func add(_ message: ChatMessage) { messages.append(message) }

    /// Removes what a cloud model wrote and the questions that led to it, for "turn off and delete".
    public mutating func removeCloudAnswers() {
        var kept: [ChatMessage] = []
        for message in messages {
            guard message.brain == .cloud else { kept.append(message); continue }
            // What was decided on the way to this answer goes with it.
            while kept.last?.outcome != nil { kept.removeLast() }
            if kept.last?.role == .person { kept.removeLast() }
            // Asked again, the question stands behind what was done for it. A record of another open question stays with that one.
            if kept.last(where: { $0.outcome == nil })?.role != .person { while kept.last?.outcome != nil { kept.removeLast() } }
        }
        messages = kept
    }

    /// The last question, while nothing but the record of a decision came after it.
    private var unanswered: Int? { messages.lastIndex { $0.outcome == nil }.flatMap { messages[$0].role == .person ? $0 : nil } }
    public var hasUnanswered: Bool { unanswered != nil }

    /// Takes the open question out, to ask it again with today's date. The record of a change that was carried out stays, because the change does.
    public mutating func takeUnanswered() -> String? {
        guard let index = unanswered else { return nil }
        let text = messages[index].text
        messages = messages[..<index] + messages[index...].filter { $0.outcome == .done }
        return text
    }

    /// The records of changes that were carried out for a question without an answer, right before the open one.
    public var alreadyDone: [String] {
        guard let index = unanswered else { return [] }
        return messages[..<index].reversed().prefix { $0.outcome != nil }.filter { $0.outcome == .done }.reversed().map(\.text)
    }

    public struct Exchange: Equatable, Sendable {
        public var question: String
        public var answer: String
        /// Who answered.
        public var brain: BrainKind?
        public var askedAt: Date?

        public init(question: String, answer: String, brain: BrainKind? = nil, askedAt: Date? = nil) {
            self.question = question
            self.answer = answer
            self.brain = brain
            self.askedAt = askedAt
        }

        var tokens: Int { estimatedTokens(question) + estimatedTokens(answer) }
    }

    /// Answered questions, oldest first. Unanswered ones and notices are left out.
    public var exchanges: [Exchange] {
        var result: [Exchange] = []
        var question: ChatMessage?
        for message in messages {
            switch message.role {
            case .person: question = message
            case .buddy:
                if let question { result.append(Exchange(question: question.text, answer: message.text, brain: message.brain, askedAt: question.date)) }
                question = nil
            case .notice: break
            }
        }
        return result
    }

    /// The newest exchanges with the cloud model that fit, whole ones only, oldest first. What was asked and answered on this
    /// device stays here.
    public func recentExchanges(maxTokens: Int, maxCount: Int = 4) -> [Exchange] {
        var result: [Exchange] = []
        var used = 0
        for exchange in exchanges.reversed() where exchange.brain == .cloud {
            guard result.count < maxCount, used + exchange.tokens <= maxTokens else { break }
            used += exchange.tokens
            result.append(exchange)
        }
        return result.reversed()
    }

    /// The last answered questions, for the small model on the device. Only questions: an old answer is full of old values.
    public func earlierQuestions(maxCount: Int = 2, timeZone: TimeZone = .current) -> [EarlierQuestion] {
        exchanges.suffix(maxCount).compactMap { exchange in
            exchange.askedAt.map { EarlierQuestion(day: DayKey($0, timeZone: timeZone), text: String(exchange.question.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(160))) }
        }
    }
}

public struct EarlierQuestion: Equatable, Sendable {
    public var day: DayKey
    public var text: String

    public init(day: DayKey, text: String) {
        self.day = day
        self.text = text
    }
}
