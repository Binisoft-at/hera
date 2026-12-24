import Foundation
import HeraBase

/// One of the models the person's key can use, as Anthropic's list describes it. The app names none by itself: the list is read from
/// the account, and what differs between models comes from it too.
public struct ClaudeModel: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var createdAt: Date?
    /// Levels of thought the list names for it. Empty: none, or the list didn't say. Then a request leaves them out.
    public var efforts: [ClaudeRequest.Effort]
    /// It keeps to a JSON schema, for answers that are data and for the inputs of tools.
    public var takesSchemas: Bool
    /// The day Anthropic switches it off, when that is planned.
    public var retiresOn: DayKey?

    public init(id: String, name: String? = nil, createdAt: Date? = nil, efforts: [ClaudeRequest.Effort] = [], takesSchemas: Bool = false, retiresOn: DayKey? = nil) {
        self.id = id
        self.name = name ?? id
        self.createdAt = createdAt
        self.efforts = efforts
        self.takesSchemas = takesSchemas
        self.retiresOn = retiresOn
    }

    /// One entry of the list. nil without an id, and for a model that is already switched off.
    init?(_ json: JSONValue) {
        guard let id = json["id"]?.string, !id.isEmpty, json["lifecycle"]?.string != "retired" else { return nil }
        let can = json["capabilities"], effort = can?["effort"]
        self.init(id: id, name: json["display_name"]?.string, createdAt: json["created_at"]?.string.flatMap(Self.date),
                  efforts: effort?["supported"] == false ? [] : ClaudeRequest.Effort.allCases.filter { effort?[$0.rawValue]?["supported"] == true },
                  takesSchemas: can?["structured_outputs"]?["supported"] == true, retiresOn: json["retires_at"]?.string.flatMap { DayKey(String($0.prefix(10))) })
    }

    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: .iso8601))
    }
}

/// The models of the person's account, newest first. Kept on the device and read again once a day.
public struct ClaudeModelList: Codable, Equatable, Sendable {
    public var models: [ClaudeModel]
    public var readAt: Date

    public init(_ models: [ClaudeModel], readAt: Date) {
        self.models = models.enumerated().sorted { ($1.element.createdAt ?? .distantPast, $0.offset) < ($0.element.createdAt ?? .distantPast, $1.offset) }.map(\.element)
        self.readAt = readAt
    }

    /// One page of the answer. `next`: the id to ask for more after.
    public struct Page: Equatable, Sendable {
        public var models: [ClaudeModel]
        public var next: String?
    }

    /// Asking for the list costs nothing and sends nothing personal, so it is also how a key is tested.
    public static func address(after id: String? = nil) -> URL {
        var parts = URLComponents(string: ClaudeRequest.modelsURL)!
        parts.queryItems = [URLQueryItem(name: "limit", value: "100")] + (id.map { [URLQueryItem(name: "after_id", value: $0)] } ?? [])
        return parts.url!
    }

    public static func page(from data: Data) throws -> Page {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data), let entries = json["data"]?.array else { throw ClaudeFailure.unreadable }
        return Page(models: entries.compactMap(ClaudeModel.init), next: json["has_more"] == true ? json["last_id"]?.string : nil)
    }

    public func isOld(at now: Date) -> Bool { abs(now.timeIntervalSince(readAt)) > 86_400 }

    /// What is known about the chosen model. One that isn't in the list still gets its question: only Anthropic can say that it is gone.
    public subscript(id: String) -> ClaudeModel { models.first { $0.id == id } ?? ClaudeModel(id: id) }
}

/// Tokens of one or more requests. Can be added up for the month.
public struct ClaudeUsage: Codable, Equatable, Sendable {
    /// Without the cached part.
    public var input: Int
    public var output: Int
    public var cacheWrite: Int
    public var cacheRead: Int

    public init(input: Int = 0, output: Int = 0, cacheWrite: Int = 0, cacheRead: Int = 0) {
        self.input = max(0, input)
        self.output = max(0, output)
        self.cacheWrite = max(0, cacheWrite)
        self.cacheRead = max(0, cacheRead)
    }

    public static func + (a: ClaudeUsage, b: ClaudeUsage) -> ClaudeUsage {
        ClaudeUsage(input: a.input + b.input, output: a.output + b.output, cacheWrite: a.cacheWrite + b.cacheWrite, cacheRead: a.cacheRead + b.cacheRead)
    }

    /// Everything Claude read, from the cache or not.
    public var read: Int { input + cacheWrite + cacheRead }
}

/// The tokens of this month on this device. No money: prices change, and Anthropic's Console has the exact amount.
public struct ClaudeTally: Codable, Equatable, Sendable {
    /// First day of the month.
    public var month: DayKey
    public var usage: ClaudeUsage
    public var answers: Int

    public init(month: DayKey, usage: ClaudeUsage = ClaudeUsage(), answers: Int = 0) {
        self.month = month.monthStart
        self.usage = usage
        self.answers = answers
    }

    /// Starts again at 0 in a new month.
    public mutating func add(_ usage: ClaudeUsage, on day: DayKey) {
        if day.monthStart != month { self = ClaudeTally(month: day) }
        self.usage = self.usage + usage
        answers += 1
    }

    /// "12 answers in December"
    public var title: String {
        let month = HeraFormat.month(month.month), count = HeraFormat.number(Double(answers))
        return answers == 1 ? tr("1 answer in \(month)", "1 Antwort im \(month)") : tr("\(count) answers in \(month)", "\(count) Antworten im \(month)")
    }

    /// "About 41,000 tokens read, 5,200 written"
    public var text: String {
        // Three digits are all anybody reads of a number like this.
        func short(_ count: Int) -> String {
            let step = pow(10, Double(max(0, String(count).count - 2)))
            return HeraFormat.number((Double(count) / step).rounded() * step)
        }
        return tr("About \(short(usage.read)) tokens read, \(short(usage.output)) written", "Etwa \(short(usage.read)) Token gelesen, \(short(usage.output)) geschrieben")
    }
}

/// Checks a pasted key before it is saved. Whether it really works only a request can tell
/// (`ClaudeRequest.modelsURL`, which sends no personal data).
public enum ClaudeKey {
    public enum Problem: Error, Codable, Equatable, Sendable {
        case empty, notAKey, administrator, signInToken, incomplete

        public var text: String {
            switch self {
            case .empty: tr("Paste your key here.", "Füg hier deinen Schlüssel ein.")
            case .notAKey: tr("That isn't an Anthropic key. It starts with “sk-ant-”.", "Das ist kein Anthropic-Schlüssel. Er beginnt mit „sk-ant-“.")
            case .administrator: tr("That is an administrator key. Please create a normal key for one workspace.",
                                    "Das ist ein Administrator-Schlüssel. Bitte leg einen normalen Schlüssel für einen Workspace an.")
            case .signInToken: tr("That is a sign-in token, not a key. Please create an API key in the Claude Console.",
                                  "Das ist ein Anmelde-Token, kein Schlüssel. Bitte leg in der Claude Console einen API-Schlüssel an.")
            case .incomplete: tr("The key looks cut off. Copy it again.", "Der Schlüssel wirkt abgeschnitten. Kopier ihn noch einmal.")
            }
        }
    }

    /// The key without spaces, line breaks and quotes from copying.
    public static func check(_ pasted: String) -> Result<String, Problem> {
        let key = String(pasted.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && !"\"'`“”„\u{200B}\u{FEFF}".unicodeScalars.contains($0) })
        guard !key.isEmpty else { return .failure(.empty) }
        guard key.hasPrefix("sk-ant-") else { return .failure(.notAKey) }
        if key.hasPrefix("sk-ant-admin") { return .failure(.administrator) }
        if key.hasPrefix("sk-ant-oat") { return .failure(.signInToken) }
        guard key.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_".unicodeScalars.contains($0)) }) else {
            return .failure(.notAKey)
        }
        // Real keys have about 100 characters; 40 leaves room for a shorter form and still finds half a copy.
        return key.count >= 40 ? .success(key) : .failure(.incomplete)
    }

    /// All that is ever shown of a saved key.
    public static func masked(_ key: String) -> String { key.count > 12 ? "…" + key.suffix(4) : "…" }
}
