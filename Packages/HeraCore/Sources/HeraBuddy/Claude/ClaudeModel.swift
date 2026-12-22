import Foundation
import HeraBase

/// The Claude models the owner can choose from, with what matters for the choice.
/// Ids, prices and retention: Anthropic's model and pricing pages, checked December 2026.
public struct ClaudeModel: Equatable, Identifiable, Sendable {
    /// Dollars per million tokens.
    public struct Prices: Equatable, Sendable {
        public var input: Double
        public var output: Double
        /// Kept for 5 minutes; 1.25 times the input price.
        public var cacheWrite: Double
        public var cacheRead: Double
    }

    public var id: String
    public var name: String
    public var prices: Prices
    /// Prices for a prompt with more tokens than `longPromptLimit`.
    public var longPromptPrices: Prices?
    public var longPromptLimit: Int?
    /// Days Anthropic keeps the conversation. nil: not kept by default.
    public var retentionDays: Int?
    /// Another Claude model may answer when the safety check of this one stops a harmless question.
    public var hasFallback: Bool
    public var summary: LocalText

    public static let opus56 = ClaudeModel(
        id: "claude-opus-5-6", name: "Claude Opus 5.6",
        prices: Prices(input: 4, output: 20, cacheWrite: 5, cacheRead: 0.2), retentionDays: 30, hasFallback: true,
        summary: LocalText("The newest and most capable of these. Anthropic keeps the conversation for 30 days.",
                           "Das neueste und fähigste davon. Anthropic behält das Gespräch 30 Tage."))
    public static let opus55 = ClaudeModel(
        id: "claude-opus-5-5", name: "Claude Opus 5.5",
        prices: Prices(input: 4, output: 20, cacheWrite: 5, cacheRead: 0.2), retentionDays: nil, hasFallback: true,
        summary: LocalText("Same price. The conversation isn't kept by default.",
                           "Gleicher Preis. Das Gespräch wird normalerweise nicht behalten."))
    public static let sonnet56 = ClaudeModel(
        id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6",
        prices: Prices(input: 2, output: 10, cacheWrite: 2.5, cacheRead: 0.1), retentionDays: nil, hasFallback: true,
        summary: LocalText("Half the price, a bit faster. Not kept by default.",
                           "Halber Preis, etwas schneller. Wird normalerweise nicht behalten."))
    public static let haiku55 = ClaudeModel(
        id: "claude-haiku-5-5", name: "Claude Haiku 5.5",
        prices: Prices(input: 0.1, output: 0.5, cacheWrite: 0.125, cacheRead: 0.01),
        longPromptPrices: Prices(input: 0.5, output: 2.5, cacheWrite: 0.625, cacheRead: 0.05), longPromptLimit: 100_000,
        retentionDays: nil, hasFallback: false,
        summary: LocalText("Costs almost nothing. Good for simple questions. Not kept by default.",
                           "Kostet fast nichts. Gut für einfache Fragen. Wird normalerweise nicht behalten."))

    public static let all = [opus56, opus55, sonnet56, haiku55]
    /// The model Anthropic recommends to start with.
    public static let standard = opus56

    /// Models that can answer in place of a chosen one (`hasFallback`), for what the answer costs. Nobody can choose them.
    /// Prices from Anthropic's list, December 2026.
    static let fallbacks = [
        fallback("claude-opus-5", "Claude Opus 5", Prices(input: 5, output: 25, cacheWrite: 6.25, cacheRead: 0.5)),
        fallback("claude-opus-4-8", "Claude Opus 4.8", Prices(input: 5, output: 25, cacheWrite: 6.25, cacheRead: 0.5)),
        fallback("claude-sonnet-5-5", "Claude Sonnet 5.5", Prices(input: 2, output: 10, cacheWrite: 2.5, cacheRead: 0.1)),
        fallback("claude-sonnet-5", "Claude Sonnet 5", Prices(input: 2, output: 10, cacheWrite: 2.5, cacheRead: 0.2)),
    ]

    private static func fallback(_ id: String, _ name: String, _ prices: Prices) -> ClaudeModel {
        ClaudeModel(id: id, name: name, prices: prices, retentionDays: nil, hasFallback: false, summary: LocalText("", ""))
    }

    /// nil for an id this version doesn't know; the app then falls back to `standard` and asks again.
    public static func known(_ id: String) -> ClaudeModel? { all.first { $0.id == id } }

    /// The model that answered (`turn.modelID`), also one that stepped in.
    public static func answering(_ id: String) -> ClaudeModel? { known(id) ?? fallbacks.first { $0.id == id } }

    public var retentionText: String {
        guard let retentionDays else {
            return tr("Anthropic doesn't keep the conversation by default.", "Anthropic behält das Gespräch normalerweise nicht.")
        }
        return tr("Anthropic keeps the conversation for \(retentionDays) days.", "Anthropic behält das Gespräch \(retentionDays) Tage.")
    }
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

    /// Dollars for one request. An estimate: the bill comes from Anthropic, and an attempt that was declined
    /// before another model answered is not in here.
    public func cost(_ model: ClaudeModel) -> Double {
        let prompt = input + cacheWrite + cacheRead
        let isLong = model.longPromptLimit.map { prompt > $0 } ?? false
        let prices = isLong ? model.longPromptPrices ?? model.prices : model.prices
        return (Double(input) * prices.input + Double(output) * prices.output
            + Double(cacheWrite) * prices.cacheWrite + Double(cacheRead) * prices.cacheRead) / 1_000_000
    }
}

/// What the cloud model has cost so far in a month. The app stores one and adds each answer.
public struct ClaudeSpending: Codable, Equatable, Sendable {
    /// First day of the month.
    public var month: DayKey
    public var dollars: Double
    public var answers: Int

    public init(month: DayKey, dollars: Double = 0, answers: Int = 0) {
        self.month = month.monthStart
        self.dollars = dollars
        self.answers = answers
    }

    /// Starts again at 0 in a new month. Pass the model that answered (`ClaudeModel.answering(turn.modelID)`), or the chosen one
    /// when this version doesn't know it. nil counts an answer without a price.
    public mutating func add(_ usage: ClaudeUsage, model: ClaudeModel?, on day: DayKey) {
        if day.monthStart != month { self = ClaudeSpending(month: day) }
        dollars += model.map(usage.cost) ?? 0
        answers += 1
    }

    public var text: String {
        let amount = Self.text(dollars: dollars)
        return answers == 1 ? tr("About \(amount) for 1 answer in \(HeraFormat.month(month.month))", "Etwa \(amount) für 1 Antwort im \(HeraFormat.month(month.month))")
            : tr("About \(amount) for \(answers) answers in \(HeraFormat.month(month.month))", "Etwa \(amount) für \(answers) Antworten im \(HeraFormat.month(month.month))")
    }

    /// "$0.08", in German "0,08 $"; less than a cent is said in words.
    public static func text(dollars: Double) -> String {
        guard dollars.isFinite, dollars > 0 else { return price(0) }
        return dollars < 0.01 ? tr("less than 1 cent", "weniger als 1 Cent") : price(dollars)
    }

    private static func price(_ dollars: Double) -> String {
        let number = HeraFormat.number(dollars, decimals: 2)
        return tr("$" + number, number + "\u{00A0}$")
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
