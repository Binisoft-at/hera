import Foundation

/// One finished request to the Messages API. The app puts `headers` and `bodyData()` into a URL request and
/// reads the answer with `ClaudeStreamParser`.
public struct ClaudeRequest: Equatable, Sendable {
    public static let messagesURL = "https://api.anthropic.com/v1/messages"
    /// GET with `testHeaders`: checks a key without sending any personal data.
    public static let modelsURL = "https://api.anthropic.com/v1/models"
    public static let version = "2026-10-21"
    /// Pings can be 30 seconds apart while the model thinks, so three may be missed.
    public static let idleTimeout = 90.0
    /// For the whole answer, however often something arrives. A long program takes more than five minutes to write.
    public static let totalTimeout = 600.0
    /// Thinking counts too, and a program takes a few thousand tokens. Unused tokens cost nothing.
    public static let defaultMaxTokens = 16_000

    public enum Effort: String, Codable, CaseIterable, Sendable {
        /// Enough for a short chat answer.
        case low
        /// For longer work such as writing a program or reading a report.
        case medium, high
    }

    public var body: JSONValue
    /// Values of the `anthropic-beta` header.
    public var betas: [String]

    /// Sampling settings, a thinking budget and a forced tool are left out on purpose: current models reject them. What only some models
    /// take goes along when the list of models says so. `format`: a JSON schema when the answer has to be data and not text.
    public init(model: ClaudeModel, system: String, tools: [ToolSpec] = [], messages: [JSONValue], effort: Effort = .low, format: JSONValue? = nil,
                maxTokens: Int = ClaudeRequest.defaultMaxTokens, allowsTools: Bool = true, allowsFallback: Bool = true) {
        var body: [String: JSONValue] = [
            "model": .string(model.id),
            "max_tokens": .number(Double(max(1, maxTokens))),
            "stream": true,
            // Marks the end of the chat so far; the fixed part has its own mark below.
            "cache_control": ["type": "ephemeral"],
            "system": [["type": "text", "text": .string(system), "cache_control": ["type": "ephemeral"]]],
            "messages": .array(messages),
        ]
        var output: [String: JSONValue] = [:]
        if model.efforts.contains(effort) { output["effort"] = .string(effort.rawValue) }
        if let format, model.takesSchemas { output["format"] = ["type": "json_schema", "schema": format] }
        if !output.isEmpty { body["output_config"] = .object(output) }
        if !tools.isEmpty {
            body["tools"] = .array(tools.map { tool in
                // Long inputs (a whole program) arrive while they are written. `ToolSpec.check` checks them, whoever wrote them.
                var entry: [String: JSONValue] = ["name": .string(tool.name), "description": .string(tool.description), "eager_input_streaming": true, "input_schema": tool.schema]
                if model.takesSchemas { entry["strict"] = true }
                return .object(entry)
            })
            // The list stays the same for the whole chat; only the permission changes.
            if !allowsTools { body["tool_choice"] = ["type": "none"] }
        }
        betas = []
        if allowsFallback {
            body["fallbacks"] = "default"
            betas = [Self.fallbackBeta]
        }
        self.body = .object(body)
    }

    private static let fallbackBeta = "server-side-fallback-2026-07-01"

    /// The same request without the extra that this error names, or nil when it names none that is in here. The list of models doesn't say
    /// everything about them. Only names are looked for: the message itself is for people and can change.
    public func without(namedIn error: Data) -> ClaudeRequest? {
        guard let message = (try? JSONDecoder().decode(JSONValue.self, from: error))?["error"]?["message"]?.string?.lowercased(), var body = body.object else { return nil }
        var result = self
        if message.contains("fallback"), body["fallbacks"] != nil {
            body["fallbacks"] = nil
            result.betas.removeAll { $0 == Self.fallbackBeta }
        } else if message.contains("effort"), let output = body["output_config"]?.object, output["effort"] != nil {
            body["output_config"] = output.count == 1 ? nil : .object(output.filter { $0.key != "effort" })
        } else if ["output_config", "json_schema"].contains(where: message.contains), body["output_config"] != nil {
            body["output_config"] = nil
        } else if let word = ["eager_input_streaming", "strict"].first(where: message.contains), let tools = body["tools"]?.array, tools.contains(where: { $0[word] != nil }) {
            body["tools"] = .array(tools.map { .object(($0.object ?? [:]).filter { $0.key != word }) })
        } else { return nil }
        result.body = .object(body)
        return result
    }

    /// The key is only here, never in the body.
    public func headers(key: String) -> [String: String] {
        var result = Self.testHeaders(key: key)
        result["content-type"] = "application/json"
        if !betas.isEmpty { result["anthropic-beta"] = betas.joined(separator: ",") }
        return result
    }

    public static func testHeaders(key: String) -> [String: String] {
        ["x-api-key": key, "anthropic-version": version]
    }

    public func bodyData() throws -> Data { try body.data() }

    var messages: [JSONValue] { body["messages"]?.array ?? [] }

    /// The conversation in plain text, without the fixed instructions.
    public var readableText: String { Self.readableText(messages) }

    static func readableText(_ messages: [JSONValue]) -> String {
        messages.flatMap { message -> [String] in
            let blocks = message["content"]?.array ?? []
            return blocks.compactMap { block in
                switch block["type"]?.string {
                case "text": block["text"]?.string
                case "tool_use": block["name"]?.string.map { "\($0) \(block["input"]?.text() ?? "")" }
                case "tool_result": block["content"]?.string
                default: nil
                }
            }
        }.joined(separator: "\n\n")
    }
}
