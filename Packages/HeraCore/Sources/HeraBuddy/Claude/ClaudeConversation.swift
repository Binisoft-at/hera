import Foundation
import HeraBase

/// A chat with Claude as the API sees it. It only ever grows at the end: the models check that nothing before
/// their own thinking was changed, and prompt caching needs the same bytes. So instructions, tools and earlier
/// messages can't be edited here. Another tone, model or tool list means a new conversation.
public struct ClaudeConversation: Equatable, Sendable {
    public let model: ClaudeModel
    public let system: String
    public let tools: [ToolSpec]
    /// Names that are taken out of everything that is sent, such as the owner's.
    public let hiddenNames: [String]
    public private(set) var messages: [JSONValue] = []
    /// The day of the last question. On another day its facts would be told as today's, so the conversation starts afresh.
    public internal(set) var day: DayKey?
    /// Tool rounds since the last question.
    public private(set) var toolRounds = 0
    /// Calls that still need a result.
    public private(set) var openCalls: [ToolCall] = []
    /// Lines of facts the model already has, by id.
    private var sentFacts: [String: String] = [:]
    /// Places of our own requests for a correction. They repeat what was wrong, so nothing in them counts as known.
    private var corrections: Set<Int> = []
    private var checkpoint: Checkpoint?

    /// State before the last question, to take it back.
    private struct Checkpoint: Equatable, Sendable {
        var messageCount: Int
        var sentFacts: [String: String]
        var day: DayKey?
    }

    /// Looking things up five times is enough for one question; then it has to answer (design choice).
    public static let maxToolRounds = 5
    /// About this many tokens the chat starts afresh, to keep the price of a question small (design choice).
    public static let restartTokens = 24_000

    public init(model: ClaudeModel, system: String, tools: [ToolSpec] = [], hiddenNames: [String] = []) {
        self.model = model
        self.system = system
        self.tools = tools
        self.hiddenNames = hiddenNames
    }

    private static let doneNote = "[Already carried out for the person's last question, before you could answer. Don't propose it again."

    /// Adds a question with the facts that are new or changed since the last one.
    /// - Parameter done: changes this conversation doesn't know about, because it was stopped after them.
    public mutating func ask(_ question: String, facts: [BuddyFact], done: [String] = []) {
        checkpoint = Checkpoint(messageCount: messages.count, sentFacts: sentFacts, day: day)
        var content = openCalls.map { Self.block(ToolResult(callID: $0.id, text: "Not done: the owner went on with another question.", isError: true)) }
        openCalls = []
        toolRounds = 0
        let fresh = facts.compactMap { fact -> String? in
            let line = clean(FactSheet.line(fact))
            guard sentFacts[fact.id] != line else { return nil }
            sentFacts[fact.id] = line
            return line
        }
        if !fresh.isEmpty {
            let title = messages.isEmpty ? "FACTS" : "FACTS (new or changed)"
            content.append(Self.text(([title] + fresh).joined(separator: "\n")))
        }
        if !done.isEmpty { content.append(Self.text(([Self.doneNote] + done.map(clean)).joined(separator: "\n") + "]")) }
        let question = clean(question).trimmingCharacters(in: .whitespacesAndNewlines)
        content.append(Self.text(question.isEmpty ? "?" : question))
        messages.append(["role": "user", "content": .array(content)])
    }

    /// Asks for the answer again after a check failed.
    public mutating func askAgain(_ instruction: String) {
        corrections.insert(messages.count)
        messages.append(["role": "user", "content": [Self.text(instruction)]])
    }

    /// Adds the model's answer. False when there is nothing to keep, as after a refusal; then call `takeBack()`.
    @discardableResult
    public mutating func add(_ turn: ClaudeTurn) -> Bool {
        switch turn.next {
        case .giveUp: return false
        case .show, .showCutOff, .runTools: break
        }
        messages.append(["role": "assistant", "content": .array(turn.echo)])
        openCalls = turn.toolCalls
        if !turn.toolCalls.isEmpty { toolRounds += 1 }
        return true
    }

    /// Results of all open calls, in one message as the API wants it. A call without a result gets an error,
    /// so the chat stays valid.
    public mutating func add(results: [ToolResult]) {
        guard !openCalls.isEmpty else { return }
        let content = openCalls.map { call in
            var result = results.first { $0.callID == call.id } ?? ToolResult(callID: call.id, text: "This didn't work.", isError: true)
            result.text = clean(result.text)
            return Self.block(result)
        }
        openCalls = []
        messages.append(["role": "user", "content": .array(content)])
    }

    /// Takes the last question and everything after it back, so the chat can go on after an error.
    public mutating func takeBack() {
        guard let checkpoint else { return }
        messages.removeSubrange(checkpoint.messageCount...)
        corrections = corrections.filter { $0 < checkpoint.messageCount }
        sentFacts = checkpoint.sentFacts
        day = checkpoint.day
        openCalls = []
        toolRounds = 0
        self.checkpoint = nil
    }

    public func request(effort: ClaudeRequest.Effort = .low, maxTokens: Int = ClaudeRequest.defaultMaxTokens,
                        allowsFallback: Bool = true) -> ClaudeRequest {
        ClaudeRequest(model: model, system: system, tools: tools, messages: messages, effort: effort, maxTokens: maxTokens,
                      allowsTools: toolRounds < Self.maxToolRounds, allowsFallback: allowsFallback)
    }

    /// All text the model has seen or written into a tool so far. Its answer may use these numbers, and no others.
    public var knownText: String {
        let blocks = messages.enumerated().filter { !corrections.contains($0.offset) }.flatMap { _, message in
            (message["content"]?.array ?? []).map { (block: $0, isPerson: message["role"]?.string == "user") }
        }
        let failed = Set(blocks.filter { $0.block["is_error"] == true }.compactMap { $0.block["tool_use_id"]?.string })
        return blocks.compactMap { block, isPerson in
            switch block["type"]?.string {
            case "text": isPerson ? block["text"]?.string : nil
            // An error only repeats what the model wrote itself.
            case "tool_result": block["is_error"] == true ? nil : block["content"]?.string
            // A plan it wrote for the person may be described afterwards, but not one that Hera refused.
            case "tool_use": failed.contains(block["id"]?.string ?? "") ? nil : block["input"]?.object?.values.compactMap(\.string).joined(separator: "\n")
            default: nil
            }
        }.joined(separator: "\n")
    }

    /// A change was carried out here. Before that, "I've saved it" can't be true.
    public var hasConfirmedChange: Bool {
        messages.contains { message in
            (message["content"]?.array ?? []).contains { block in
                block["type"]?.string == "tool_result" && block["is_error"] != true && block["content"]?.string == ToolResult.doneText
                    || message["role"]?.string == "user" && block["text"]?.string?.hasPrefix(Self.doneNote) == true
            }
        }
    }

    public var estimatedTokens: Int {
        HeraBuddy.estimatedTokens(system) + tools.reduce(0) { $0 + HeraBuddy.estimatedTokens($1.description + $1.schema.text()) }
            + messages.reduce(0) { $0 + HeraBuddy.estimatedTokens($1.text()) }
    }

    /// Check before a new question, never between a tool call and its result.
    public var shouldRestart: Bool { openCalls.isEmpty && estimatedTokens > Self.restartTokens }

    /// A new conversation that knows the last exchanges as plain text. Without the old thinking blocks, which
    /// only fit the old conversation; and without facts, so the next question brings a full set. Each question says when it was asked.
    public func restarted(with exchanges: [BuddyChat.Exchange], today: DayKey, timeZone: TimeZone = .current) -> ClaudeConversation {
        var result = ClaudeConversation(model: model, system: system, tools: tools, hiddenNames: hiddenNames)
        for exchange in exchanges where !exchange.answer.allSatisfy(\.isWhitespace) {
            let note = Self.note(exchange.askedAt.map { DayKey($0, timeZone: timeZone) }, today: today)
            result.messages.append(["role": "user", "content": [Self.text(note), Self.text(clean(exchange.question.isEmpty ? "?" : exchange.question))]])
            result.messages.append(["role": "assistant", "content": [Self.text(clean(exchange.answer))]])
        }
        return result
    }

    /// Without a time of day: the number check would take it for a value that may be named.
    private static func note(_ day: DayKey?, today: DayKey) -> String {
        guard let day, day != today else { return "[Asked earlier today. Values may have changed since; the newest FACTS count.]" }
        let weekday = HeraLanguage.$forced.withValue(false) { HeraFormat.weekday(day.weekday) }
        return "[Asked on \(weekday), \(day.text). Every value in this question and in its answer is from that day, not from today.]"
    }

    private func clean(_ text: String) -> String { PrivacyFilter.scrub(text, names: hiddenNames) }

    private static func text(_ text: String) -> JSONValue { ["type": "text", "text": .string(text)] }

    private static func block(_ result: ToolResult) -> JSONValue {
        var block: [String: JSONValue] = ["type": "tool_result", "tool_use_id": .string(result.callID),
                                          "content": .string(result.text.isEmpty ? "Nothing." : result.text)]
        if result.isError { block["is_error"] = true }
        return .object(block)
    }
}
