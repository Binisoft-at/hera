import Foundation
import HeraBase

/// A value that is written as one short text, the same in stored JSON and in a cell of the Hera file.
/// One spelling for both means one parser and one set of tests.
public protocol TextCoded: Codable, Hashable, Sendable {
    init?(code: String)
    var code: String { get }
}

public extension TextCoded {
    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let value = Self(code: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not readable: \(text)"))
        }
        self = value
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(code)
    }
}

/// Reads stored data leniently: a missing or unreadable field gets its default, a broken list element is left out.
/// `PlanArchive` reports what was left out.
extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)).flatMap { $0 } ?? fallback
    }

    func optional<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)).flatMap { $0 }
    }

    func list<T: Decodable>(_ key: Key) -> [T] {
        guard var container = try? nestedUnkeyedContainer(forKey: key) else { return [] }
        var result: [T] = []
        while !container.isAtEnd {
            let before = container.currentIndex
            if let element = try? container.decode(T.self) { result.append(element) } else { _ = try? container.decode(Ignored.self) }
            // A decoder that does not move on would loop forever.
            if container.currentIndex == before { break }
        }
        return result
    }
}

private struct Ignored: Decodable { init(from decoder: Decoder) throws {} }

enum PlanWords {
    /// Lower-case letters and digits only, umlauts as two letters: "Time asleep", "time_asleep" and "timeAsleep" are the same word.
    static func squeeze(_ text: String) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars {
            switch scalar {
            case "a"..."z", "0"..."9": result.unicodeScalars.append(scalar)
            case "ä": result += "ae"
            case "ö": result += "oe"
            case "ü": result += "ue"
            case "ß": result += "ss"
            case "₂": result += "2"
            default:
                guard !scalar.isASCII else { continue }
                let plain = String(scalar).folding(options: .diacriticInsensitive, locale: nil)
                if let first = plain.unicodeScalars.first, ("a"..."z").contains(first) { result.unicodeScalars.append(first) }
            }
        }
        return result
    }

    /// A stable id: letters, digits, "-", "_" and ".", at most 64 characters. Keeps upper case, because journal ids use it ("lateMeal").
    static func key(_ text: String) -> String {
        var result = ""
        for character in text.precomposedStringWithCanonicalMapping {
            switch character {
            case "ä", "Ä": result += "ae"
            case "ö", "Ö": result += "oe"
            case "ü", "Ü": result += "ue"
            case "ß": result += "ss"
            case "-", "_", ".": result.append(character)
            default:
                if character.isASCII, character.isLetter || character.isNumber {
                    result.append(character)
                } else if character.isLetter {
                    result += squeeze(String(character))
                } else if result.last != "-" {
                    result.append("-")
                }
            }
        }
        while let first = result.first, "-_.".contains(first) { result.removeFirst() }
        result = String(result.prefix(64))
        while let last = result.last, "-_.".contains(last) { result.removeLast() }
        return result
    }

    /// A list in one cell: "a; b | c".
    static func list(_ text: String, separators: String = ";|\n") -> [String] {
        text.split { separators.contains($0) }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    static func bool(_ text: String) -> Bool? {
        switch squeeze(text) {
        case "yes", "y", "true", "1", "ja", "j", "wahr", "x", "done", "erledigt": true
        case "no", "n", "false", "0", "nein", "falsch": false
        default: ["✓", "✔", "✅"].contains(text) ? true : nil
        }
    }

    /// Number of single-letter edits between two words, or nil when it is more than `limit`. Used to suggest the right name.
    static func distance(_ a: String, _ b: String, limit: Int) -> Int? {
        let a = Array(a.utf8), b = Array(b.utf8)
        guard abs(a.count - b.count) <= limit, a.count <= 64, b.count <= 64 else { return nil }
        var previous = Array(0...b.count)
        for i in 0..<a.count {
            var current = [i + 1]
            for j in 0..<b.count {
                current.append(min(previous[j + 1] + 1, current[j] + 1, previous[j] + (a[i] == b[j] ? 0 : 1)))
            }
            previous = current
        }
        return previous[b.count] <= limit ? previous[b.count] : nil
    }

    /// The known word closest to a misspelled one.
    static func closest(_ word: String, in known: [String]) -> String? {
        let wanted = squeeze(word)
        guard wanted.count >= 3 else { return nil }
        let limit = max(1, wanted.count / 4)
        var best: (word: String, distance: Int)?
        for candidate in known {
            guard let distance = distance(wanted, squeeze(candidate), limit: limit) else { continue }
            if best.map({ distance < $0.distance }) ?? true { best = (candidate, distance) }
        }
        return best?.word
    }
}

/// Numbers as people and other programs write them.
enum PlanNumber {
    /// "7.5", "7,5", "10,000", "10.000,5", "−3". `thousands` decides what "10.000" and "10,000" mean:
    /// ten thousand for whole-number metrics such as steps, otherwise a dot is a decimal point.
    static func parse(_ text: String, thousands: Bool = false) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: "\u{202F}", with: "")
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "").replacingOccurrences(of: " ", with: "")
        guard !t.isEmpty, t.count <= 32, t.allSatisfy({ $0.isASCII && ($0.isNumber || "+-.,".contains($0)) }) else { return nil }
        let commas = t.filter { $0 == "," }.count, dots = t.filter { $0 == "." }.count
        if let comma = t.lastIndex(of: ","), let dot = t.lastIndex(of: ".") {
            // The last separator is the decimal one.
            t = comma > dot ? t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                : t.replacingOccurrences(of: ",", with: "")
        } else if commas + dots > 1 {
            guard groupsOfThree(t) else { return nil }
            t = t.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: ".", with: "")
        } else if commas + dots == 1 {
            let grouped = groupsOfThree(t) && !t.hasPrefix("0") && !t.hasPrefix("-0")
            t = thousands && grouped ? t.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: ".", with: "")
                : t.replacingOccurrences(of: ",", with: ".")
        }
        guard let value = Double(t), value.isFinite else { return nil }
        return value
    }

    private static func groupsOfThree(_ text: String) -> Bool {
        let parts = text.split(omittingEmptySubsequences: false) { $0 == "," || $0 == "." }
        guard let first = parts.first, parts.count > 1 else { return false }
        let head = first.filter(\.isNumber).count
        return (1...3).contains(head) && parts.dropFirst().allSatisfy { $0.count == 3 && $0.allSatisfy(\.isNumber) }
    }

    /// Shortest exact text with a decimal point, for files: 7, 7.5, −0.25.
    static func code(_ value: Double) -> String {
        guard value.isFinite else { return "" }
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        return "\(value)"
    }
}

/// Lengths of time in the file: "45s", "1m 30s", "2h". Kept in seconds with one decimal.
public enum PlanDuration {
    /// The longest step or session. A longer one is a typing mistake (24 hours).
    public static let longest = 86_400.0

    enum BareUnit { case seconds, minutes }

    /// Reads "90s", "1:30", "4 min", "1h 10m", "2,5 Min.". A number without a unit is returned with `hadUnit` false.
    static func parse(_ raw: String, bare: BareUnit) -> (seconds: Double, hadUnit: Bool)? {
        let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: "''", with: "s").replacingOccurrences(of: "\"", with: "s")
            .replacingOccurrences(of: "′", with: "m").replacingOccurrences(of: "'", with: "m")
        guard !text.isEmpty, text.count <= 40 else { return nil }
        if text.contains(":") {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false).map { PlanNumber.parse(String($0)) }
            guard (2...3).contains(parts.count), parts.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
            let values = parts.compactMap { $0 }
            let total = values.count == 2 ? values[0] * 60 + values[1] : values[0] * 3_600 + values[1] * 60 + values[2]
            return checked(total, true)
        }
        if let number = PlanNumber.parse(text) { return checked(bare == .minutes ? number * 60 : number, false) }
        var total = 0.0, number = "", unit = "", found = false
        func flush() -> Bool {
            guard !number.isEmpty else { return unit.isEmpty }
            guard let value = PlanNumber.parse(number), let factor = factors[unit] else { return false }
            total += value * factor
            found = true
            number = ""
            unit = ""
            return true
        }
        for character in text {
            if character.isNumber || ((character == "." || character == ",") && unit.isEmpty) {
                if !unit.isEmpty, !flush() { return nil }
                number.append(character)
            } else if character.isLetter {
                unit.append(character)
            } else if character != " ", character != "." {
                return nil
            }
        }
        guard flush(), found else { return nil }
        return checked(total, true)
    }

    private static let factors: [String: Double] = [
        "s": 1, "sec": 1, "secs": 1, "second": 1, "seconds": 1, "sek": 1, "sekunde": 1, "sekunden": 1,
        "m": 60, "min": 60, "mins": 60, "minute": 60, "minutes": 60, "minuten": 60,
        "h": 3_600, "hr": 3_600, "hrs": 3_600, "hour": 3_600, "hours": 3_600, "std": 3_600, "stunde": 3_600, "stunden": 3_600,
    ]

    private static func checked(_ seconds: Double, _ hadUnit: Bool) -> (Double, Bool)? {
        guard seconds.isFinite, seconds > 0, seconds <= longest else { return nil }
        return ((seconds * 10).rounded() / 10, hadUnit)
    }

    /// "1m 30s" for the file.
    static func code(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "" }
        let tenths = Int((min(seconds, longest) * 10).rounded())
        let hours = tenths / 36_000, minutes = tenths % 36_000 / 600, rest = Double(tenths % 600) / 10
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours)h") }
        if minutes > 0 { parts.append("\(minutes)m") }
        if rest > 0 { parts.append(PlanNumber.code(rest) + "s") }
        return parts.joined(separator: " ")
    }

    /// "45 s", "4 min", "1 min 30 s", "1 h 10 min". The unit signs are the same in both languages.
    public static func text(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0 s" }
        let total = Int(min(seconds, longest * 366).rounded())
        let hours = total / 3_600, minutes = total % 3_600 / 60, rest = total % 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours) h") }
        if minutes > 0 { parts.append("\(minutes) min") }
        if rest > 0, hours == 0 { parts.append("\(rest) s") }
        return parts.isEmpty ? "0 s" : parts.joined(separator: " ")
    }

    /// "4:05" or "1:02:03" for a running timer.
    public static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(min(seconds, longest).rounded(.up))
        let hours = total / 3_600, minutes = total % 3_600 / 60, rest = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}

/// A stable hash (FNV-1a, 64 bit) for file names and seeds. The same on every device and in every app version. Not for security.
public enum StableHash {
    public static func number(_ parts: [String]) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for part in parts {
            for byte in part.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x100_0000_01b3
            }
            // Separator, so ["ab", "c"] and ["a", "bc"] differ.
            hash ^= 0x1f
            hash = hash &* 0x100_0000_01b3
        }
        return hash
    }

    public static func hex(_ parts: [String]) -> String {
        let text = String(number(parts), radix: 16)
        return String(repeating: "0", count: max(0, 16 - text.count)) + text
    }
}
