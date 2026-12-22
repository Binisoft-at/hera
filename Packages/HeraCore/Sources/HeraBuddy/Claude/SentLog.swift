import Foundation
import HeraBase

/// Everything that went to Claude, word for word, for the person to read. Filled right before each request leaves, so it also
/// holds what was sent for an answer that was stopped, failed or was taken back. Only kept until Hera is closed.
public struct SentLog: Equatable, Sendable {
    public private(set) var parts: [String] = []
    /// A request repeats the whole conversation. Only what comes after this is new.
    private var last: [JSONValue] = []

    public init() {}

    public mutating func add(_ request: ClaudeRequest) {
        let messages = request.messages
        let known = zip(messages, last).prefix { $0 == $1 }.count
        last = messages
        let text = ClaudeRequest.readableText(Array(messages.dropFirst(known)))
        if !text.isEmpty { parts.append(text) }
    }

    /// nil when nothing was sent.
    public var text: String? { parts.isEmpty ? nil : parts.joined(separator: "\n\n") }
}
