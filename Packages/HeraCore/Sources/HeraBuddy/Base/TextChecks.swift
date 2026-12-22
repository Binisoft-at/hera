import Foundation
import HeraBase

/// Tells English from German by small words that exist in only one of them.
public enum LanguageGuard {
    /// nil when the text is too short to tell.
    public static func isGerman(_ text: String) -> Bool? {
        var german = 0, english = 0
        for word in text.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }) {
            if germanWords.contains(word) { german += 1 }
            if englishWords.contains(word) { english += 1 }
            if word.contains(where: { "äöüß".contains($0) }) { german += 1 }
        }
        guard german != english, max(german, english) >= 1 else { return nil }
        // One hit in a long text is chance.
        guard max(german, english) >= 2 || text.count < 60 else { return nil }
        return german > english
    }

    // Left out because both languages have them: am, an, in, so, was, war, die, also, hat, rest, wind.
    private static let germanWords: Set<Substring> = [
        "der", "das", "den", "dem", "des", "und", "oder", "ist", "sind", "bist", "nicht", "kein", "keine", "du", "dein", "deine", "deinen",
        "deiner", "deinem", "dir", "dich", "ich", "mir", "mich", "mein", "meine", "ein", "eine", "einen", "einem", "einer", "mit", "für",
        "von", "vom", "heute", "gestern", "morgen", "auf", "zu", "zum", "zur", "noch", "wie", "warum", "wann", "wieso", "soll", "kann",
        "habe", "haben", "wird", "werden", "bei", "nach", "aus", "über", "als", "aber", "wenn", "schon", "nur", "auch", "es", "sich", "viel",
        "um", "etwas", "gut", "trainieren", "schlafen", "erholung", "schlaf", "belastung", "energie", "trink", "geh", "nimm", "zeig",
        "vor", "beim", "fehlt", "leicht",
    ]
    private static let englishWords: Set<Substring> = [
        "the", "and", "or", "is", "are", "not", "no", "you", "your", "i", "my", "me", "a", "with", "for", "of", "today", "yesterday", "on", "to",
        "still", "how", "why", "when", "what", "should", "can", "could", "have", "has", "had", "will", "at", "by", "from", "but", "if", "it",
        "that", "this", "than", "usual", "did", "do", "does", "much", "low", "high", "go", "there", "last", "night", "recovery", "sleep",
        "strain", "energy", "take", "keep", "easy", "good", "were", "yet", "as", "be", "up", "out", "enough", "show", "let",
    ]
}

/// How long a text may be, so it fits its place.
public struct TextLimits: Codable, Equatable, Sendable {
    public var characters: Int
    public var sentences: Int

    public init(characters: Int, sentences: Int) {
        self.characters = characters
        self.sentences = sentences
    }

    /// One line on a phone, at most two.
    public static let hint = TextLimits(characters: 110, sentences: 2)
    /// The card under the rings: three to five lines.
    public static let card = TextLimits(characters: 420, sentences: 8)
    /// Models are asked for 2 to 4 sentences; this is where it stops being short.
    public static let answer = TextLimits(characters: 900, sentences: 9)

    public func allows(_ text: String) -> Bool {
        text.count <= characters && Self.sentenceCount(text) <= sentences
    }

    static func sentenceCount(_ text: String) -> Int {
        var count = 0
        var pendingStop = false, hasContent = false
        for character in text {
            if ".!?…".contains(character) {
                pendingStop = hasContent
            } else if character.isWhitespace {
                if pendingStop || character.isNewline && hasContent { count += 1; hasContent = false }
                pendingStop = false
            } else {
                // "7.5" and "z.B." go on without a space, so no sentence ended.
                pendingStop = false
                hasContent = true
            }
        }
        return count + (hasContent ? 1 : 0)
    }
}

public enum AnswerProblem: Equatable, Sendable {
    case empty
    /// Numbers that are in no fact.
    case unknownNumbers([String])
    /// Words from `WordingGuard`.
    case wording([String])
    case wrongLanguage
    case tooLong
}

public enum AnswerVerdict: Equatable, Sendable {
    case show
    /// Ask the same model once more with this added.
    case retry(instruction: String)
    /// Show the fixed text instead.
    case useTemplate([AnswerProblem])
}

/// All checks an answer has to pass before it is shown.
public struct AnswerCheck: Equatable, Sendable {
    public var allowed: AllowedNumbers
    public var isGerman: Bool
    public var limits: TextLimits
    /// Whether "I've saved it" can be true: only after the person confirmed a change in this conversation.
    public var mayClaimSaved = false

    public init(allowed: AllowedNumbers, isGerman: Bool, limits: TextLimits = .answer) {
        self.allowed = allowed
        self.isGerman = isGerman
        self.limits = limits
    }

    /// The facts the model got, and the question: numbers the person typed may be repeated.
    public init(facts: [BuddyFact], question: String = "", toolResults: [String] = [], today: DayKey? = nil,
                isGerman: Bool, limits: TextLimits = .answer) {
        var allowed = AllowedNumbers(facts: facts, today: today)
        allowed.add(text: question)
        for result in toolResults { allowed.add(text: result) }
        self.init(allowed: allowed, isGerman: isGerman, limits: limits)
    }

    public func problems(in answer: String) -> [AnswerProblem] {
        guard answer.contains(where: \.isLetter) else { return [.empty] }
        var result = contentProblems(in: answer)
        if LanguageGuard.isGerman(answer) == !isGerman { result.append(.wrongLanguage) }
        if !limits.allows(answer) { result.append(.tooLong) }
        return result
    }

    /// What can be judged from a single sentence.
    func contentProblems(in text: String) -> [AnswerProblem] {
        var result: [AnswerProblem] = []
        let numbers = NumberGuard.unknownNumbers(in: text, allowed: allowed)
        if !numbers.isEmpty { result.append(.unknownNumbers(numbers)) }
        let kinds = Set(WordingGuard.Kind.allCases).subtracting(mayClaimSaved ? [.saved] : [])
        let words = WordingGuard.findings(in: text, kinds: kinds).map(\.text)
        if !words.isEmpty { result.append(.wording(words)) }
        return result
    }

    /// `attempt` starts at 0. One retry, because a second one rarely helps and costs time or money.
    public func verdict(for answer: String, attempt: Int) -> AnswerVerdict {
        let problems = problems(in: answer)
        if problems.isEmpty { return .show }
        return attempt < 1 ? .retry(instruction: instruction(for: problems)) : .useTemplate(problems)
    }

    /// For the model, so always in English.
    func instruction(for problems: [AnswerProblem]) -> String {
        let reasons = problems.map { problem -> String in
            switch problem {
            case .empty: "Your answer was empty."
            case .unknownNumbers(let numbers): "You used numbers that are not in FACTS: \(numbers.joined(separator: ", ")). Leave them out."
            case .wording(let words): "Don't use these words: \(words.joined(separator: ", ")). Describe a pattern, not a cause or an illness. No blame, no hurry, no praise for a value, and nothing is saved before a tool result says so."
            case .wrongLanguage: "You MUST answer in \(isGerman ? "German" : "English")."
            case .tooLong: "Your answer was too long. Use 2 to 4 short sentences."
            }
        }
        return (reasons + ["Write the answer again. Don't mention this note."]).joined(separator: " ")
    }
}

/// Lets a streamed answer through sentence by sentence, each one checked first. So text still appears while the
/// model writes, but an invented number is never visible.
public struct SentenceGate: Sendable {
    private let check: AnswerCheck
    private var waiting = ""
    /// Everything the model wrote, also what was held back.
    public private(set) var fullText = ""
    /// Why the gate closed. After that nothing more comes out.
    public private(set) var problems: [AnswerProblem] = []

    public init(check: AnswerCheck) { self.check = check }

    public var isClosed: Bool { !problems.isEmpty }

    /// The text that may be shown now, often empty.
    public mutating func feed(_ text: String) -> String {
        fullText += text
        guard !isClosed else { return "" }
        waiting += text
        guard let end = Self.lastSentenceEnd(in: waiting) else { return "" }
        let ready = String(waiting[..<end])
        waiting = String(waiting[end...])
        return release(ready)
    }

    /// Call when the answer is complete.
    public mutating func finish() -> String {
        defer { waiting = "" }
        return isClosed ? "" : release(waiting)
    }

    private mutating func release(_ text: String) -> String {
        problems = check.contentProblems(in: text)
        return isClosed ? "" : text
    }

    /// After ". " or a line break. Not after a digit: "22. Dezember" and "7. 5" are not finished.
    private static func lastSentenceEnd(in text: String) -> String.Index? {
        var result: String.Index?
        var previous: Character = " ", beforePrevious: Character = " "
        for index in text.indices {
            let character = text[index]
            if character.isNewline || character.isWhitespace && ".!?…".contains(previous) && !beforePrevious.isNumber {
                result = text.index(after: index)
            }
            beforePrevious = previous
            previous = character
        }
        return result
    }
}
