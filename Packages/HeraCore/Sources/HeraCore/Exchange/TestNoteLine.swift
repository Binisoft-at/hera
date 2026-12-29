import Foundation

/// The way for test notes into a chat with Claude: a task in the person's own Claude account that Hera may start with a text. The token can do
/// that one thing. It can't read anything, neither in the task nor in the account.
public struct TestNoteLine: Codable, Equatable, Sendable {
    public let task: String
    public let token: String

    /// What the service takes. More comes back as an error.
    public static let longestText = 65_536

    public init(task: String, token: String) {
        self.task = task
        self.token = token
    }

    // MARK: Setting up

    public enum Problem: Error, Equatable, Sendable {
        case noAddress, noToken
        /// A key for the Claude API, which pays for answers and opens no task.
        case isAPIKey
    }

    /// Finds both in whatever was copied: the address and the token one after the other, or the whole example with everything in it.
    public static func read(_ copied: String) -> Result<TestNoteLine, Problem> {
        let task = first("trig_", of: copied, extra: ""), token = first("sk-ant-oat01-", of: copied, extra: "-_")
        guard let token else { return .failure(copied.contains("sk-ant-api") ? .isAPIKey : task == nil ? .noAddress : .noToken) }
        guard let task else { return .failure(.noAddress) }
        return .success(TestNoteLine(task: task, token: token))
    }

    private static func first(_ start: String, of text: String, extra: String) -> String? {
        guard let begin = text.range(of: start) else { return nil }
        let rest = text[begin.upperBound...].prefix { $0.isASCII && ($0.isLetter || $0.isNumber || extra.contains($0)) }
        return rest.count >= 8 ? start + rest : nil
    }

    // MARK: Sending

    /// Always this host, whatever stood in the copied text.
    public var url: URL { URL(string: "https://api.anthropic.com/v1/claude_code/routines/\(task)/fire")! }

    public var headers: [String: String] {
        ["Authorization": "Bearer \(token)", "anthropic-version": "2026-10-21", "anthropic-beta": "experimental-cc-routine-2026-04-01", "Content-Type": "application/json"]
    }

    public static func body(_ text: String) throws -> Data { try JSONEncoder().encode(["text": text]) }

    public enum Answer: Equatable, Sendable {
        /// With the address of the chat it went to.
        case arrived(chat: URL?)
        case wrongToken, noAccess, taskIsGone, taskIsPaused, busy
        /// At most 30 an hour. Minutes until it goes on, if the service says so.
        case tooMany(minutes: Int?)
        case refused(status: Int)
    }

    public static func answer(status: Int, retryAfter: String? = nil, body: Data) -> Answer {
        switch status {
        case 200..<300:
            let fields = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any], chat = (fields?["claude_code_session_url"] as? String).flatMap(URL.init(string:))
            // It is opened with a tap, so it has to be what it says.
            return .arrived(chat: chat?.scheme == "https" && chat?.host == "claude.ai" ? chat : nil)
        case 400: return .taskIsPaused
        case 401: return .wrongToken
        case 403: return .noAccess
        case 404: return .taskIsGone
        case 429: return .tooMany(minutes: retryAfter.flatMap(Double.init).map { max(1, Int(($0 / 60).rounded(.up))) })
        case 500...599: return .busy
        default: return .refused(status: status)
        }
    }
}
