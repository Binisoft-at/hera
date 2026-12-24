import Foundation

/// Cuts a byte stream into lines, wherever the network splits it: inside a line, a letter or a line ending.
public struct LineSplitter: Sendable {
    private var buffer: [UInt8] = []
    private var skipsLineFeed = false

    public init() {}

    /// The lines that are complete now, without their endings. Accepts \n, \r\n and \r.
    public mutating func feed<Bytes: Sequence>(_ bytes: Bytes) -> [String] where Bytes.Element == UInt8 {
        var lines: [String] = []
        for byte in bytes {
            if skipsLineFeed {
                skipsLineFeed = false
                if byte == 0x0A { continue }
            }
            switch byte {
            case 0x0A, 0x0D:
                lines.append(take())
                skipsLineFeed = byte == 0x0D
            default: buffer.append(byte)
            }
        }
        return lines
    }

    /// What is left when the stream ends without a line break.
    public mutating func finish() -> String? { buffer.isEmpty ? nil : take() }

    private mutating func take() -> String {
        defer { buffer.removeAll(keepingCapacity: true) }
        return String(decoding: buffer, as: UTF8.self)
    }
}

/// What happened in the stream, for the screen.
public enum ClaudeStreamEvent: Equatable, Sendable {
    /// The model that answers; not always the one that was asked.
    case started(modelID: String)
    /// Nothing to read yet, but it is working.
    case thinking
    case text(String)
    case toolStarted(name: String)
    case finished
}

/// Builds the answer from the stream. Needs only the `data:` lines, because each carries its own type and
/// URLSession's `bytes.lines` leaves out the empty lines between events.
public struct ClaudeStreamParser: Sendable {
    private var blocks: [Int: [String: JSONValue]] = [:]
    private var toolInput: [Int: String] = [:]
    private var stopReason: String?
    private var usage: [String: Int] = [:]
    private var modelID = ""
    private var splitter = LineSplitter()
    public private(set) var isFinished = false

    public init() {}

    /// For raw bytes in pieces of any size.
    public mutating func feed(data: Data) throws -> [ClaudeStreamEvent] {
        try splitter.feed(data).compactMap { try feed(line: $0) }
    }

    /// For whole lines. Throws a `ClaudeFailure` when the stream reports an error or can't be read.
    @discardableResult
    public mutating func feed(line: String) throws -> ClaudeStreamEvent? {
        guard line.hasPrefix("data:") else { return nil }
        guard let event = try? JSONValue(text: String(line.dropFirst(5))) else { throw ClaudeFailure.unreadable }
        switch event["type"]?.string {
        case "message_start":
            modelID = event["message"]?["model"]?.string ?? ""
            add(usage: event["message"]?["usage"])
            return .started(modelID: modelID)
        case "content_block_start":
            guard let index = event["index"]?.int, let block = event["content_block"]?.object else { return nil }
            blocks[index] = block
            switch block["type"]?.string {
            case "tool_use": return .toolStarted(name: block["name"]?.string ?? "")
            case "thinking", "redacted_thinking": return .thinking
            case "fallback":
                guard let model = event["content_block"]?["to"]?["model"]?.string else { return nil }
                modelID = model
                return .started(modelID: model)
            default: return nil
            }
        case "content_block_delta": return delta(event)
        case "message_delta":
            if let reason = event["delta"]?["stop_reason"]?.string { stopReason = reason }
            add(usage: event["usage"])
        case "message_stop":
            isFinished = true
            return .finished
        case "error":
            throw ClaudeFailure.make(status: nil, errorType: event["error"]?["type"]?.string, retryAfter: nil)
        default: break // ping, and event types that don't exist yet
        }
        return nil
    }

    private mutating func delta(_ event: JSONValue) -> ClaudeStreamEvent? {
        guard let index = event["index"]?.int, let delta = event["delta"] else { return nil }
        switch delta["type"]?.string {
        case "text_delta":
            append(delta["text"], to: "text", at: index)
            return delta["text"]?.string.flatMap { $0.isEmpty ? nil : .text($0) }
        case "thinking_delta":
            append(delta["thinking"], to: "thinking", at: index)
            return .thinking
        case "signature_delta": append(delta["signature"], to: "signature", at: index)
        case "input_json_delta": toolInput[index, default: ""] += delta["partial_json"]?.string ?? ""
        default: break
        }
        return nil
    }

    /// The whole answer. Throws when the connection ended before the message did.
    public func turn() throws -> ClaudeTurn {
        guard isFinished else { throw ClaudeFailure.connectionLost }
        var content: [JSONValue] = [], text = "", calls: [ToolCall] = []
        for index in blocks.keys.sorted() {
            guard var block = blocks[index] else { continue }
            switch block["type"]?.string {
            case "tool_use":
                // After any other stop the call may be cut off. It must not run and can't be sent back.
                guard stopReason == "tool_use" else { continue }
                let raw = toolInput[index] ?? ""
                let input = raw.isEmpty ? block["input"] ?? .object([:]) : try? JSONValue(text: raw)
                block["input"] = input ?? .object([:])
                calls.append(ToolCall(id: block["id"]?.string ?? "", name: block["name"]?.string ?? "",
                                      input: input ?? .object([:]), unreadableInput: input == nil ? raw : nil))
            case "text": text += block["text"]?.string ?? ""
            default: break
            }
            content.append(.object(block))
        }
        return ClaudeTurn(modelID: modelID, content: content, text: text, toolCalls: calls,
                          stop: ClaudeTurn.Stop(stopReason), usage: ClaudeUsage(
                            input: usage["input_tokens"] ?? 0, output: usage["output_tokens"] ?? 0,
                            cacheWrite: usage["cache_creation_input_tokens"] ?? 0, cacheRead: usage["cache_read_input_tokens"] ?? 0))
    }

    private mutating func append(_ value: JSONValue?, to key: String, at index: Int) {
        guard let more = value?.string else { return }
        blocks[index, default: [:]][key] = .string((blocks[index]?[key]?.string ?? "") + more)
    }

    /// The numbers in `message_delta` are totals, so they replace the earlier ones.
    private mutating func add(usage value: JSONValue?) {
        for (key, number) in value?.object ?? [:] { if let number = number.int { usage[key] = number } }
    }
}

/// One finished answer of the model.
public struct ClaudeTurn: Equatable, Sendable {
    public enum Stop: Equatable, Sendable {
        case finished, tools, cutOff, refused, schemaFailed, contextFull
        case other(String)

        init(_ reason: String?) {
            switch reason {
            case "end_turn", "stop_sequence": self = .finished
            case "tool_use": self = .tools
            case "max_tokens": self = .cutOff
            case "refusal": self = .refused
            case "schema_enforcement_failed": self = .schemaFailed
            case "model_context_window_exceeded": self = .contextFull
            default: self = .other(reason ?? "none")
            }
        }
    }

    public var modelID: String
    /// All blocks as they came, thinking and signatures included. They go back to the model unchanged.
    public var content: [JSONValue]
    public var text: String
    /// Empty unless the model stopped to use tools.
    public var toolCalls: [ToolCall]
    public var stop: Stop
    public var usage: ClaudeUsage

    public init(modelID: String, content: [JSONValue], text: String, toolCalls: [ToolCall], stop: Stop, usage: ClaudeUsage) {
        self.modelID = modelID
        self.content = content
        self.text = text
        self.toolCalls = toolCalls
        self.stop = stop
        self.usage = usage
    }

    public enum NextStep: Equatable, Sendable {
        /// Check the text, then show it.
        case show(String)
        /// Show it together with `ClaudeFailure.cutOff`.
        case showCutOff(String)
        /// Run all calls and send all results together.
        case runTools([ToolCall])
        /// Forget this answer. `retryDelay`: the same request may work when sent once more.
        case giveUp(ClaudeFailure)
    }

    /// Look here before reading `text`: a refused answer can hold half a sentence.
    public var next: NextStep {
        switch stop {
        case .finished: text.contains { !$0.isWhitespace } ? .show(text) : .giveUp(.emptyAnswer)
        case .tools: toolCalls.isEmpty ? .giveUp(.unreadable) : .runTools(toolCalls)
        case .cutOff: text.contains { !$0.isWhitespace } ? .showCutOff(text) : .giveUp(.cutOff)
        case .refused: .giveUp(.refused)
        case .schemaFailed: .giveUp(.schemaFailed)
        case .contextFull: .giveUp(.tooLarge)
        case .other: .giveUp(.unreadable)
        }
    }

    /// Seconds until the same request is sent again, because this answer can't be used. nil: take it as it is.
    public func retryDelay(attempt: Int) -> Double? {
        if case .giveUp(let failure) = next { failure.retryDelay(attempt: attempt, hasStarted: true) } else { nil }
    }

    /// The content to send back. Unchanged, except after a switch to another model in the middle of an answer:
    /// then thinking and tool calls from before the switch must be left out.
    var echo: [JSONValue] {
        guard let last = content.lastIndex(where: { $0["type"]?.string == "fallback" }) else { return content }
        return content.enumerated().filter { index, block in
            index >= last || ["text", "fallback"].contains(block["type"]?.string)
        }.map(\.element)
    }
}
