import Foundation
import HeraBase

/// Language of a spoken text. Not the app's language: a German program stays German when the app is switched to English.
public enum SpeechLanguage: String, Codable, CaseIterable, Sendable {
    case english = "en", german = "de"

    public init(code: String, fallbackGerman: Bool = HeraLanguage.isGerman) {
        let word = PlanWords.squeeze(code)
        self = word.hasPrefix("de") || word == "german" ? .german : word.hasPrefix("en") ? .english : fallbackGerman ? .german : .english
    }

    /// Spoken German needs longer per word: longer words, same speaking rate per syllable. Measured in Maria.
    var pace: Double { self == .german ? 0.88 : 1 }

    /// Runs a block with all texts in this language, for the breathing cues.
    func wording<T>(_ body: () -> T) -> T { HeraLanguage.$forced.withValue(self == .german, operation: body) }
}

/// One thing the player does, in order.
public enum GuideEvent: Hashable, Sendable {
    /// Speak, and go on after at least `minimum` seconds (counting on a beat).
    case speak(SpeechClip, minimum: Double)
    case silence(Double)
    case bell
    /// Paced breathing. The first `spoken` breaths are guided by the voice, the rest by the circle and soft tones.
    case breathe(BreathPattern, seconds: Double, spoken: Int)
}

/// A piece of text that becomes one audio file.
public struct SpeechClip: Codable, Hashable, Sendable {
    public var text: String
    public var style: VoiceStyle
    /// Neighbouring sentences: the voice keeps its melody across files. Not part of the cache key.
    public var previous: String
    public var next: String
    /// Estimated length in seconds.
    public var seconds: Double
}

/// Reads the script markup of the `say` column:
/// `[pause 5s]`, `[pause]` (1.5 s), `[breath]` (3 s), `[count 10]` (one number per second), `[count 10 every 6s]`, `[countdown 5]`,
/// `[bell]`, `[breathe 4-0-6-0 x5]` (five breaths) and `[breathe 4-0-6-0 2m]`. German words work as well.
/// The same markup as in Maria, plus bell and breathe.
public enum SpeechScript {
    enum Piece: Equatable {
        case text(String)
        case pause(Double)
        case beats([String], every: Double)
        case bell
        case breathe(BreathPattern, seconds: Double)
    }

    static let shortPause = 1.5
    static let breathPause = 3.0
    /// Longer silence belongs into a step of its own.
    static let longestPause = 600.0
    /// How many breaths the voice guides before it falls silent; after that people have the rhythm.
    static let spokenBreaths = 2

    /// The markup that could not be read, to report it. It is never spoken.
    static func unknownMarks(_ text: String) -> [String] { parse(text, language: .english).unknown }

    static func pieces(_ text: String, language: SpeechLanguage) -> [Piece] { parse(text, language: language).pieces }

    private static func parse(_ text: String, language: SpeechLanguage) -> (pieces: [Piece], unknown: [String]) {
        var pieces: [Piece] = [], unknown: [String] = [], buffer = ""
        func flush() {
            let words = buffer.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if words.contains(where: { $0.isLetter || $0.isNumber }) { pieces.append(.text(words)) }
            buffer = ""
        }
        var index = text.startIndex
        let lastClose = text.lastIndex(of: "]") ?? text.startIndex
        while index < text.endIndex {
            if text[index] == "[", index < lastClose, let close = text[index...].firstIndex(of: "]") {
                let inner = String(text[text.index(after: index)..<close])
                if let mark = mark(inner, language) {
                    flush()
                    if case .pause(let more) = mark, case .pause(let before)? = pieces.last {
                        pieces[pieces.count - 1] = .pause(min(before + more, longestPause))
                    } else {
                        pieces.append(mark)
                    }
                } else {
                    unknown.append("[\(inner)]")
                }
                index = text.index(after: close)
            } else {
                buffer.append(text[index])
                index = text.index(after: index)
            }
        }
        flush()
        return (pieces, unknown)
    }

    private static func mark(_ inner: String, _ language: SpeechLanguage) -> Piece? {
        let words = inner.lowercased().replacingOccurrences(of: ":", with: " ").split(whereSeparator: \.isWhitespace).map(String.init)
        guard let head = words.first else { return nil }
        let rest = Array(words.dropFirst())
        switch head {
        case "pause", "break", "silence", "wait", "stille", "warte":
            guard !rest.isEmpty else { return .pause(shortPause) }
            // Rebuilt from the original, because the colon of "1:30" matters.
            let amount = inner.lowercased().trimmingCharacters(in: .whitespaces).dropFirst(head.count).trimmingCharacters(in: CharacterSet(charactersIn: " :="))
            return PlanDuration.parse(amount, bare: .seconds).map { .pause(min(max($0.seconds, 0.2), longestPause)) }
        case "breath", "atemzug": return .pause(breathPause)
        case "bell", "gong", "glocke": return .bell
        case "count", "countdown", "zähle", "zählen", "zähl": return count(rest, down: head == "countdown", language)
        case "breathe", "atme", "atmen":
            guard let first = rest.first, let pattern = BreathPattern(code: first) else { return nil }
            guard rest.count > 1 else { return .breathe(pattern, seconds: pattern.cycleSeconds * 5) }
            let amount = rest.dropFirst().joined(separator: " ")
            let digits = amount.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "×", with: "x")
            if digits.hasPrefix("x"), let breaths = Int(digits.dropFirst()), (1...100).contains(breaths) {
                return .breathe(pattern, seconds: pattern.cycleSeconds * Double(breaths))
            }
            return PlanDuration.parse(amount, bare: .seconds).map { .breathe(pattern, seconds: min($0.seconds, 3_600)) }
        default: return nil
        }
    }

    private static func count(_ words: [String], down: Bool, _ language: SpeechLanguage) -> Piece? {
        var numbers: [Int] = [], every = 1.0, index = 0
        while index < words.count {
            if ["every", "alle", "each"].contains(words[index]) {
                let amount = words[(index + 1)...].joined(separator: " ")
                guard let interval = PlanDuration.parse(amount, bare: .seconds) else { return nil }
                every = min(max(interval.seconds, 0.5), 60)
                break
            }
            for part in words[index].split(separator: "-") { if let number = Int(part) { numbers.append(number) } }
            index += 1
        }
        guard let first = numbers.first else { return nil }
        let from = numbers.count > 1 ? first : down ? first : 1
        let to = numbers.count > 1 ? numbers[1] : down ? 1 : first
        guard (0...100).contains(from), (0...100).contains(to) else { return nil }
        let words = stride(from: from, through: to, by: to >= from ? 1 : -1).map { NumberWords.word($0, language) }
        return .beats(words, every: every)
    }

    /// Splits text into sentences. "z. B." and "Dr." don't end one.
    static func sentences(_ text: String) -> [String] {
        var result: [String] = [], current = ""
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            current.append(characters[index])
            if ".!?…".contains(characters[index]) {
                while index + 1 < characters.count, ".!?…\"'”“»«)".contains(characters[index + 1]) {
                    index += 1
                    current.append(characters[index])
                }
                let ends = index + 1 >= characters.count || characters[index + 1].isWhitespace
                if ends, !endsWithAbbreviation(current) {
                    result.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                }
            }
            index += 1
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { result.append(rest) }
        return result.filter { $0.contains { $0.isLetter || $0.isNumber } }
    }

    private static let abbreviations: Set<String> = ["dr", "mr", "mrs", "ms", "st", "vs", "etc", "ca", "bzw", "usw", "evtl", "ggf", "inkl", "nr", "min", "sek"]

    private static func endsWithAbbreviation(_ text: String) -> Bool {
        guard text.hasSuffix("."), !text.hasSuffix("..") else { return false }
        let word = text.dropLast().reversed().prefix { $0.isLetter }.reversed()
        return word.count == 1 || abbreviations.contains(String(word).lowercased())
    }

    /// Words to speak without markup, for captions.
    public static func plainText(_ text: String) -> String {
        pieces(text, language: .english).compactMap { if case .text(let words) = $0 { words } else { nil } }.joined(separator: " ")
    }

    /// The script as things to do, in order.
    static func events(_ text: String, style: VoiceStyle, language: SpeechLanguage) -> [GuideEvent] {
        let pieces = pieces(text, language: language)
        var result: [GuideEvent] = []
        var clips: [Int] = []
        for piece in pieces {
            switch piece {
            case .pause(let seconds): result.append(.silence(seconds))
            case .bell: result.append(.bell)
            case .breathe(let pattern, let seconds): result.append(.breathe(pattern, seconds: seconds, spoken: spokenBreaths))
            case .beats(let words, let every):
                // Counted words keep no neighbours: "three" is the same file in every script.
                result += words.map { .speak(clip($0, style, language), minimum: every) }
            case .text(let words):
                let parts = style.sentenceGap > 0 ? sentences(words).flatMap(pieces(ofLong:)) : paragraphs(words)
                for (index, part) in parts.enumerated() {
                    clips.append(result.count)
                    result.append(.speak(clip(part, style, language), minimum: 0))
                    if index < parts.count - 1, style.sentenceGap > 0 { result.append(.silence(style.sentenceGap)) }
                }
            }
        }
        // Neighbours give the voice its melody. A few sentences are enough.
        for (position, index) in clips.enumerated() {
            guard case .speak(var clip, let minimum) = result[index] else { continue }
            if position > 0, case .speak(let before, _) = result[clips[position - 1]] { clip.previous = String(before.text.suffix(300)) }
            if position + 1 < clips.count, case .speak(let after, _) = result[clips[position + 1]] { clip.next = String(after.text.prefix(300)) }
            result[index] = .speak(clip, minimum: minimum)
        }
        return result
    }

    /// Longest text of one audio file. ElevenLabs takes 5,000 (v3) to 40,000 (flash v2.5) characters per request, 10,000 for multilingual v2
    /// ("Models" page, read December 2026 through search results). Far below that, a changed word only costs a few sentences.
    static let clipLimit = 600

    /// Sentences joined up to `clipLimit` characters, for styles without a pause between sentences.
    private static func paragraphs(_ text: String) -> [String] {
        var result: [String] = []
        for sentence in sentences(text).flatMap(pieces(ofLong:)) {
            if let last = result.last, last.count + sentence.count + 1 <= clipLimit {
                result[result.count - 1] = last + " " + sentence
            } else {
                result.append(sentence)
            }
        }
        return result
    }

    /// A sentence longer than the limit is cut at a comma or a space.
    private static func pieces(ofLong sentence: String) -> [String] {
        guard sentence.count > clipLimit else { return [sentence] }
        var result: [String] = [], rest = Substring(sentence)
        while rest.count > clipLimit {
            let head = rest.prefix(clipLimit)
            let cut = head.lastIndex(where: { ",;:".contains($0) }).map { rest.index(after: $0) } ?? head.lastIndex(of: " ") ?? head.endIndex
            result.append(rest[..<cut].trimmingCharacters(in: .whitespaces))
            rest = rest[cut...].drop(while: \.isWhitespace)
        }
        if !rest.isEmpty { result.append(String(rest)) }
        return result.filter { !$0.isEmpty }
    }

    static func clip(_ text: String, _ style: VoiceStyle, _ language: SpeechLanguage) -> SpeechClip {
        SpeechClip(text: text, style: style, previous: "", next: "", seconds: seconds(of: text, style, language))
    }

    private static func seconds(of text: String, _ style: VoiceStyle, _ language: SpeechLanguage) -> Double {
        let words = text.split(whereSeparator: \.isWhitespace).filter { $0.contains { $0.isLetter || $0.isNumber } }.count
        // 0.35 s for the breath at the end of a sentence, 0.2 s at a comma: typical for read text.
        let stops = Double(text.filter { ".!?…".contains($0) }.count) * 0.35 + Double(text.filter { ",;:–".contains($0) }.count) * 0.2
        return ((Double(words) * 60 / (style.wordsPerMinute * language.pace) + stops) * 10).rounded() / 10
    }

    /// Estimated length of a script, pauses and breathing included.
    public static func seconds(_ text: String, style: VoiceStyle = .calm, language: SpeechLanguage) -> Double {
        length(events(text, style: style, language: language))
    }

    static func length(_ events: [GuideEvent]) -> Double {
        events.reduce(0) { total, event in
            switch event {
            case .speak(let clip, let minimum): total + max(clip.seconds, minimum)
            case .silence(let seconds): total + seconds
            case .bell: total
            case .breathe(_, let seconds, _): total + seconds
            }
        }
    }
}

public extension VoiceStyle {
    /// Speaking pace in English, as in Maria.
    var wordsPerMinute: Double {
        switch self {
        case .meditative: 116
        case .calm: 131
        case .neutral: 150
        case .motivational: 160
        case .prayerful: 111
        case .sleepy: 102
        }
    }

    /// Silence between sentences. Slow styles leave room to follow; the values are Maria's.
    var sentenceGap: Double {
        switch self {
        case .meditative: 0.7
        case .calm: 0.4
        case .neutral, .motivational: 0
        case .prayerful: 0.8
        case .sleepy: 1
        }
    }
}

/// Numbers as words, so the voice doesn't say "five" in a German sentence.
enum NumberWords {
    private static let en = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
                             "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let enTens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    private static let de = ["null", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf", "dreizehn",
                             "vierzehn", "fünfzehn", "sechzehn", "siebzehn", "achtzehn", "neunzehn"]
    private static let deTens = ["", "", "zwanzig", "dreißig", "vierzig", "fünfzig", "sechzig", "siebzig", "achtzig", "neunzig"]

    /// 0…100; anything else as digits.
    static func word(_ number: Int, _ language: SpeechLanguage) -> String {
        guard (0...100).contains(number) else { return "\(number)" }
        let german = language == .german
        if number == 100 { return german ? "hundert" : "one hundred" }
        if number < 20 { return german ? de[number] : en[number] }
        let tens = number / 10, ones = number % 10
        if german { return ones == 0 ? deTens[tens] : (ones == 1 ? "ein" : de[ones]) + "und" + deTens[tens] }
        return ones == 0 ? enTens[tens] : enTens[tens] + "-" + en[ones]
    }
}
