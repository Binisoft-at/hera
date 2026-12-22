import Foundation
import HeraBase

public struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, Sendable {
        case person, buddy
        /// Shown in the chat, but never sent to a model: errors and hints.
        case notice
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

    public init(id: UUID = UUID(), role: Role, text: String, date: Date, brain: BrainKind? = nil, facts: [BuddyFact] = [], model: String? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.date = date
        self.brain = brain
        self.facts = facts
        self.model = model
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
            if kept.last?.role == .person { kept.removeLast() }
        }
        messages = kept
    }

    public struct Exchange: Equatable, Sendable {
        public var question: String
        public var answer: String
        /// Who answered.
        public var brain: BrainKind?

        public init(question: String, answer: String, brain: BrainKind? = nil) {
            self.question = question
            self.answer = answer
            self.brain = brain
        }

        var tokens: Int { estimatedTokens(question) + estimatedTokens(answer) }
    }

    /// Answered questions, oldest first. Unanswered ones and notices are left out.
    public var exchanges: [Exchange] {
        var result: [Exchange] = []
        var question: String?
        for message in messages {
            switch message.role {
            case .person: question = message.text
            case .buddy:
                if let asked = question { result.append(Exchange(question: asked, answer: message.text, brain: message.brain)) }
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
}
