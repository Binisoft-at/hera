import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The way for test notes into a chat with Claude: a private GitHub repository that all Binisoft apps share, with one open pull request for
/// each app. Texts, pictures and the log go there as one commit, and a comment tells the chat that follows the pull request.
/// The token can write in that one repository and nowhere else. Stored like this, every Binisoft app understands it.
public struct TestNoteInbox: Codable, Equatable, Sendable {
    /// "owner/name"
    public let repository: String
    public let token: String

    public static let usualRepository = "Binisoft-at/test-notes"
    public static let branch = "inbox-hera"
    static let folder = "hera"
    /// GitHub takes 65,536 characters in a comment.
    static let longestComment = 60_000

    public init(repository: String, token: String) {
        self.repository = repository
        self.token = token
    }

    // MARK: Setting up

    public enum Problem: Error, Equatable, Sendable { case noRepository, noToken }

    /// Takes the name or the address of the repository, and the token with whatever was copied around it.
    public static func read(repository: String, token: String) -> Result<TestNoteInbox, Problem> {
        var name = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        if let host = name.range(of: "github.com/", options: .caseInsensitive) { name = String(name[host.upperBound...]) }
        let parts = name.split(separator: "/").prefix(2).map { $0.hasSuffix(".git") ? String($0.dropLast(4)) : String($0) }
        let letters = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard parts.count == 2, parts.allSatisfy({ $0.allSatisfy(letters.contains) && $0.contains { $0 != "." } }) else { return .failure(.noRepository) }
        guard let start = token.range(of: "github_pat_") else { return .failure(.noToken) }
        let rest = token[start.upperBound...].prefix { $0 == "_" || ($0.isASCII && ($0.isLetter || $0.isNumber)) }
        guard rest.count >= 20 else { return .failure(.noToken) }
        return .success(TestNoteInbox(repository: parts.joined(separator: "/"), token: "github_pat_" + rest))
    }

    /// GitHub's page for a new token with everything filled in that can be. The repository is chosen there.
    public static func tokenPage(for repository: String) -> URL {
        var page = URLComponents(string: "https://github.com/settings/personal-access-tokens/new")!
        page.queryItems = [("name", "Binisoft Testnotizen"), ("description", "Sends test notes from the Binisoft apps"), ("target_name", String(repository.prefix { $0 != "/" })),
                           ("expires_in", "365"), ("contents", "write"), ("pull_requests", "write")].map { URLQueryItem(name: $0.0, value: $0.1) }
        return page.url!
    }

    // MARK: Sending

    public enum Failure: Error, Equatable, Sendable {
        case wrongToken, noAccess, isPublic, noInbox, tooLarge, tooMany, offline, busy
        case refused(status: Int)
        /// Everything is there, but nobody knows whether the comment was written.
        case unclear
    }

    /// Carries one request to GitHub: the status and the body, or an error when no answer came.
    public typealias Carrier = @Sendable (URLRequest) async throws -> (status: Int, body: Data)

    /// The number of Hera's open pull request. Only in a private repository, because the pictures can show health values.
    public func inbox(_ carrier: Carrier) async throws -> Int {
        guard try await ask("", carrier)["private"] as? Bool == true else { throw Failure.isPublic }
        let owner = repository.prefix { $0 != "/" }
        let open = try await call("GET", "/pulls?state=open&head=\(owner):\(Self.branch)", carrier: carrier) as? [[String: Any]]
        guard let number = open?.first?["number"] as? Int else { throw Failure.noInbox }
        return number
    }

    /// - Parameter load: the content of a file. One that is gone is left out.
    /// - Returns: the address of the comment.
    @discardableResult
    public func send(_ bundle: TestNoteBundle, log: String, at date: Date, load: @Sendable (TestNoteBundle.Copy) -> Data?, carrier: Carrier) async throws -> URL? {
        let number = try await inbox(carrier), folder = Self.folder + "/" + bundle.stamp(date)
        let head = try sha(await ask("/git/ref/heads/\(Self.branch)", carrier)["object"])
        let base = try sha(await ask("/git/commits/\(head)", carrier)["tree"])

        var tree: [[String: String]] = []
        func add(_ name: String, _ data: Data) async throws {
            let blob = try sha(await call("POST", "/git/blobs", ["content": data.base64EncodedString(), "encoding": "base64"], carrier: carrier))
            tree.append(["path": folder + "/" + name, "mode": "100644", "type": "blob", "sha": blob])
        }
        try await add("notes.md", Data(bundle.text(withFiles: true).utf8))
        try await add("log.txt", Data(log.utf8))
        for copy in bundle.copies { if let data = load(copy) { try await add(copy.name, data) } }

        let content = try sha(await call("POST", "/git/trees", ["base_tree": base, "tree": tree], carrier: carrier))
        let commit = try sha(await call("POST", "/git/commits", ["message": "Hera: \(bundle.notes.count) \(bundle.notes.count == 1 ? "test note" : "test notes")", "tree": content, "parents": [head]], carrier: carrier))
        _ = try await call("PATCH", "/git/refs/heads/\(Self.branch)", ["sha": commit], carrier: carrier)

        // Until here nobody was told, so it can start again. After this it could arrive twice.
        do {
            let answer = try await call("POST", "/issues/\(number)/comments", ["body": bundle.comment(folder: folder, commit: commit)], carrier: carrier)
            return Self.address((answer as? [String: Any])?["html_url"])
        } catch let failure as Failure where failure == .offline || failure == .busy {
            guard let written = try? await call("GET", "/issues/\(number)/comments?per_page=100&since=\(Self.time(date))", carrier: carrier) as? [[String: Any]] else { throw Failure.unclear }
            guard let mine = written.first(where: { ($0["body"] as? String)?.contains(folder) == true }) else { throw failure }
            return Self.address(mine["html_url"])
        }
    }

    // MARK: GitHub

    private func ask(_ path: String, _ carrier: Carrier) async throws -> [String: Any] { try await call("GET", path, carrier: carrier) as? [String: Any] ?? [:] }

    private func sha(_ answer: Any?) throws -> String {
        guard let sha = (answer as? [String: Any])?["sha"] as? String, !sha.isEmpty else { throw Failure.busy }
        return sha
    }

    private func call(_ method: String, _ path: String, _ body: [String: Any]? = nil, carrier: Carrier) async throws -> Any {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)\(path)")!)
        request.httpMethod = method
        request.httpBody = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        for (name, value) in ["Authorization": "Bearer \(token)", "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28", "User-Agent": "Hera"] {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        guard let (status, data) = try? await carrier(request) else { throw Failure.offline }
        let answer = (try? JSONSerialization.jsonObject(with: data)) ?? [:]
        switch status {
        case 200..<300: return answer
        case 401: throw Failure.wrongToken
        case 429: throw Failure.tooMany
        case 403: throw ((answer as? [String: Any])?["message"] as? String)?.localizedCaseInsensitiveContains("rate limit") == true ? Failure.tooMany : Failure.noAccess
        case 404: throw path.hasPrefix("/git/ref") ? Failure.noInbox : Failure.noAccess
        case 413: throw Failure.tooLarge
        case 500...599: throw Failure.busy
        default: throw Failure.refused(status: status)
        }
    }

    /// It is opened with a tap, so it has to be what it says.
    private static func address(_ value: Any?) -> URL? {
        (value as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" && $0.host == "github.com" ? $0 : nil }
    }

    /// "2026-12-29T14:13:00Z", a minute earlier, because the clocks can differ.
    private static func time(_ date: Date) -> String {
        let writer = ISO8601DateFormatter()
        return writer.string(from: date.addingTimeInterval(-60))
    }
}

extension TestNoteBundle {
    /// "2026-12-29-141305"
    func stamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return DayKey(date, timeZone: zone).text + "-" + [parts.hour, parts.minute, parts.second].map { String(format: "%02d", $0 ?? 0) }.joined()
    }

    /// What the chat reads: all texts, and where the files are.
    func comment(folder: String, commit: String) -> String {
        // An @ in front of a word would call whoever has that name on GitHub.
        var words = text(withFiles: true).replacingOccurrences(of: "@", with: "@\u{2060}")
        if words.utf16.count > TestNoteInbox.longestComment {
            words = String(decoding: Array(words.utf16.prefix(TestNoteInbox.longestComment)), as: UTF16.self) + tr("\n\n(cut off here, all of it is in notes.md)\n", "\n\n(hier abgeschnitten, ganz in notes.md)\n")
        }
        return "<!-- binisoft-test-notes v1 app=hera -->\n\(words)\n`\(folder)/` · \(commit)\n"
    }
}
