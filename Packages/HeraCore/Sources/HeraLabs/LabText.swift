import Foundation

// Text helpers shared by library, parser and CSV reader.

/// A compiled regular expression. The patterns are constants of this module, so a typo fails every test at once.
struct Pattern: @unchecked Sendable {
    // NSRegularExpression is immutable and documented as thread-safe.
    private let regex: NSRegularExpression

    init(_ pattern: String, ignoringCase: Bool = false) {
        do {
            regex = try NSRegularExpression(pattern: pattern, options: ignoringCase ? [.caseInsensitive] : [])
        } catch {
            preconditionFailure("Invalid pattern \(pattern)")
        }
    }

    struct Match {
        let range: Range<String.Index>
        /// 0 is the whole match; nil for a group that took no part.
        let groups: [String?]
    }

    func first(in text: String) -> Match? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).flatMap { match($0, in: text) }
    }

    func all(in text: String) -> [Match] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match($0, in: text) }
    }

    func matches(_ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    func replacing(in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    private func match(_ result: NSTextCheckingResult, in text: String) -> Match? {
        guard let range = Range(result.range, in: text) else { return nil }
        return Match(range: range, groups: (0..<result.numberOfRanges).map { index in
            Range(result.range(at: index), in: text).map { String(text[$0]) }
        })
    }
}

enum LabText {
    /// The key names are compared with: lower case, Greek letters as a b g, "%" as pct, "#" as abs, no accents,
    /// only a–z and 0–9. "Hämoglobin A1c (HbA1c)" → "hamoglobina1chba1c".
    static func key(_ name: String) -> String {
        var out = [UInt8]()
        out.reserveCapacity(name.utf8.count)
        for scalar in name.unicodeScalars {
            if scalar.isASCII { append(UInt8(scalar.value), to: &out); continue }
            switch scalar {
            case "α", "Α": out.append(UInt8(ascii: "a"))
            case "β", "Β": out.append(UInt8(ascii: "b"))
            case "γ", "Γ": out.append(UInt8(ascii: "g"))
            case "µ", "μ": out.append(UInt8(ascii: "u"))
            case "ß", "ẞ": out.append(contentsOf: Array("ss".utf8))
            default:
                // Accents and ligatures fall apart into letters and marks; the marks are dropped.
                for part in String(scalar).decomposedStringWithCompatibilityMapping.unicodeScalars where part.isASCII {
                    append(UInt8(part.value), to: &out)
                }
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func append(_ byte: UInt8, to out: inout [UInt8]) {
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"): out.append(byte)
        case UInt8(ascii: "A")...UInt8(ascii: "Z"): out.append(byte + 32)
        case UInt8(ascii: "%"): out.append(contentsOf: Array("pct".utf8))
        case UInt8(ascii: "#"): out.append(contentsOf: Array("abs".utf8))
        default: break
        }
    }

    private static let digitGroupGap = Pattern(#"(?<=\d)[\u00A0\u2009\u202F'’](?=\d{3}(?!\d))"#)
    private static let dashes = Pattern("[–—−‐‑]")
    /// "mmol/1", "mg/dI", "U/|": text recognition reads the l at the end of a unit as 1, I or |. No unit ends in one of these.
    private static let misreadLitre = Pattern(#"(?<=[A-Za-zµμ])(\s*/\s*[dmnpµμu]?)[1I|](?![\w/.,])"#)

    /// "«0,5": a "<" that was read as a quotation mark. Real quotation marks stand around a word or close again.
    private static let misreadLess = Pattern(#"(?<![\p{L}\p{N}])[«‹〈](?=\s*\d)(?!\s*[\d.,]+\s*[»›〉])"#)
    private static let misreadGreater = Pattern(#"(?<![\p{L}\p{N}])[»›〉](?=\s*\d)(?!\s*[\d.,]+\s*[«‹〈])"#)

    /// One line with plain spaces, hyphens and comparison signs, composed umlauts and no ligatures.
    static func clean(_ line: String) -> String {
        var text = digitGroupGap.replacing(in: line.precomposedStringWithCanonicalMapping, with: "")
        for (from, to) in [("\u{00A0}", " "), ("\u{2009}", " "), ("\u{202F}", " "), ("\t", "  "), ("\u{200B}", ""), ("\u{FEFF}", ""),
                           ("\u{00AD}", ""), ("ﬁ", "fi"), ("ﬂ", "fl"), ("≤", "<="), ("≥", ">="), ("＜", "<"), ("＞", ">"),
                           ("&lt;", "<"), ("&gt;", ">")]
        where text.contains(from) {
            text = text.replacingOccurrences(of: from, with: to)
        }
        text = dashes.replacing(in: text, with: "-")
        text = misreadGreater.replacing(in: misreadLess.replacing(in: text, with: "<"), with: ">")
        text = misreadLitre.replacing(in: text, with: "$1l")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Number of single-character edits between two keys, or nil when it is more than `limit`.
    static func distance(_ a: [UInt8], _ b: [UInt8], limit: Int) -> Int? {
        guard abs(a.count - b.count) <= limit else { return nil }
        if a == b { return 0 }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 0..<a.count {
            current[0] = i + 1
            var best = current[0]
            for j in 0..<b.count {
                current[j + 1] = min(previous[j] + (a[i] == b[j] ? 0 : 1), previous[j + 1] + 1, current[j] + 1)
                best = min(best, current[j + 1])
            }
            if best > limit { return nil }
            swap(&previous, &current)
        }
        return previous[b.count] <= limit ? previous[b.count] : nil
    }
}

enum LabUnitText {
    private static let powerOfTen = Pattern(#"^x?\*?10(?:\^|\*\*|\*|e|exp|hoch)?\+?(12|3|6|9)/"#)
    private static let superscripts: [Character: Character] = ["⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5",
                                                               "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9"]
    private static let sameUnit: [String: String] = [
        "tsd/ul": "10^3/ul", "tsd./ul": "10^3/ul", "tausend/ul": "10^3/ul", "thou/ul": "10^3/ul", "thousand/ul": "10^3/ul", "k/ul": "10^3/ul",
        "mio/ul": "10^6/ul", "mio./ul": "10^6/ul", "mill/ul": "10^6/ul", "mill./ul": "10^6/ul", "million/ul": "10^6/ul", "m/ul": "10^6/ul",
        "zellen/ul": "/ul", "cells/ul": "/ul", "zellen/nl": "/nl", "cells/nl": "/nl", "zellen/pl": "/pl", "cells/pl": "/pl",
        "sek": "s", "sec": "s", "seconds": "s", "vol%": "%", "vol.-%": "%", "vol-%": "%", "vol.%": "%",
        "mm/1h": "mm/h", "mm/std": "mm/h", "mmn.w": "mm/h", "um3": "fl", "pg/zelle": "pg", "pg/cell": "pg", "inr": "ratio",
        "mmol/molhb": "mmol/mol", "ml/min/m2": "ml/min/1.73m2",
    ]

    /// The key units are compared with. Report and library go through the same function.
    /// "x10³/µl", "Tsd./µl" and "K/µL" are one key; so are "µIU/ml" and "µU/ml".
    static func key(_ unit: String) -> String {
        var text = unit.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "[]()"))
            .lowercased()
        text = String(text.compactMap { character -> Character? in
            if let digit = superscripts[character] { return digit }
            switch character {
            case "μ", "µ": return "u"
            case "×": return "x"
            case "·": return nil
            default: return character.isWhitespace ? nil : character
            }
        })
        while text.hasSuffix(".") { text.removeLast() }
        if text.contains("mcg") { text = text.replacingOccurrences(of: "mcg", with: "ug") }
        if text.contains("γ") { text = text.replacingOccurrences(of: "γ", with: "ug") }
        if text.contains("10") { text = powerOfTen.replacing(in: text, with: "10^$1/") }
        if text.contains("g%") {
            text = text.replacingOccurrences(of: "mg%", with: "mg/dl").replacingOccurrences(of: "g%", with: "g/dl")
        }
        if text.contains("/100ml") { text = text.replacingOccurrences(of: "/100ml", with: "/dl") }
        if text.contains("ie/") { text = text.replacingOccurrences(of: "ie/", with: "u/") }
        if text.contains("iu/") { text = text.replacingOccurrences(of: "iu/", with: "u/") }
        if text.contains("m^2") { text = text.replacingOccurrences(of: "m^2", with: "m2") }
        if text.contains("um^3") { text = text.replacingOccurrences(of: "um^3", with: "um3") }
        if text.hasPrefix("ml/min/") { return "ml/min/1.73m2" }
        if text.hasPrefix("ml/s/") { return "ml/s/1.73m2" }
        return sameUnit[text] ?? text
    }

    /// Everything that looks like a unit, longest forms first because units contain digits.
    static let anyUnit = Pattern(
        #"(?:x\s*)?(?<![\d.,])10\s*(?:\^|\*\*|\*|E|e|exp|hoch)?\s*\+?(?:12|3|6|9|¹²|³|⁶|⁹)\s*/\s*[µμumnpf]?[lL]\b"#
        + #"|m[lL]\s*/\s*(?:min|s)\b(?:\s*/\s*(?:\{?1[.,]73(?:[_ ]?(?:m2|m²|m\^2|qm))?\}?))?"#
        + #"|m[lL]\s*/\s*kg\s*/\s*min\b|(?<![\w,.])/\s*min\b"#
        + #"|(?<![\w,.])[A-Za-zµμ%.]{1,8}\s*/\s*(?:100\s*|24\s*(?=h|Std)|1(?=h))?[A-Za-zµμ]{1,4}(?:²|\^2|2\b)?(?:\s*Hb\b)?(?:\s+(?:FEU|DDU))?"#
        + #"|(?<![\w,.])/\s*100\s*(?:WBC|Leuko\w*|Lkz)"#
        + #"|(?<![\w,.])/\s*[µμu]?[npul]?[lL]\b"#
        + #"|[µμu]m(?:³|\^3|3\b)"#
        + #"|mm\s*n\.\s*W\.?"#
        + #"|(?:Vol\.?-?\s?)?%|‰"#
        + #"|(?<![\w,.])(?:fl|fL|mm|pg|fmol|sec|sek|Sek\.?|s|ms|INR|Ratio|ratio|mmHg|kPa|bpm|kg|lb)(?![\w/])"#)
}
