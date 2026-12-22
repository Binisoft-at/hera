import Foundation
import HeraBase

/// The numbers an answer may contain.
public struct AllowedNumbers: Equatable, Sendable {
    /// Plain values. Durations are in here twice, as minutes and as hours.
    public var values: [Double]
    /// Lengths of time in minutes, compared with "7h 32m" and "7 hours 32 minutes".
    public var minutes: [Double]
    public var clocks: [ClockTime]
    public var days: Set<DayKey>
    /// Also checks clock times, dates and small numbers with a unit ("6 hours", "8%").
    /// Without it only values above 10 are checked.
    public var isStrict: Bool
    /// Something really is zero. A missing value isn't, and 0.16 g of caffeine doesn't make "0 ms" true.
    var knowsZero = false

    public init(values: [Double] = [], minutes: [Double] = [], clocks: [ClockTime] = [], days: Set<DayKey> = [],
                isStrict: Bool = true) {
        self.values = values
        self.minutes = minutes
        self.clocks = clocks
        self.days = days
        self.isStrict = isStrict
        knowsZero = values.contains { abs($0) < 0.5 }
    }

    public init(facts: [BuddyFact], today: DayKey? = nil) {
        self.init()
        add(facts)
        if let today { days.insert(today) }
    }

    public mutating func add(_ facts: [BuddyFact]) {
        for fact in facts {
            if let day = fact.day { days.insert(day) }
            if let effect = fact.effect {
                values.append(effect)
                knowsZero = knowsZero || abs(effect) < 0.5
            }
            if case .waiting(let have, let need) = fact.format {
                values += [Double(have), Double(need), Double(need) - Double(have)]
                knowsZero = knowsZero || have == 0
            }
            // The difference to usual or to a goal is said so often that it counts as given.
            for other in [fact.typical, fact.low, fact.high].compactMap({ $0 }) {
                guard let number = fact.number else { continue }
                if fact.isClock || fact.isDuration { add(minutes: number - other) } else { values.append((number - other) * fact.shownFactor) }
            }
            // Titles the person wrote themselves may hold numbers ("5 km run").
            add(text: fact.label.en)
            add(text: fact.label.de)
            if case .words(let words) = fact.format {
                add(text: words.en)
                add(text: words.de)
                continue
            }
            for value in [fact.number, fact.typical, fact.low, fact.high].compactMap({ $0 }) {
                if !fact.isClock, abs(value * fact.shownFactor) < 0.5 { knowsZero = true }
                if fact.isClock {
                    clocks.append(ClockTime(minutes: Int(value.rounded())))
                } else if fact.isDuration {
                    add(minutes: value)
                } else {
                    values.append(value * fact.shownFactor)
                    // The sleep bank is kept in hours but told as "3h 10m".
                    if fact.unitText == "h" { add(minutes: value * 60) }
                    // "m" and "cm", "l" and "ml", "km" and "m" are how people say it.
                    if ["ml", "m", "mg", "cm"].contains(fact.unitText) { values.append(value / (fact.unitText == "cm" ? 100 : 1_000)) }
                }
            }
        }
    }

    public mutating func add(minutes value: Double) {
        minutes.append(value)
        values += [value, value / 60]
    }

    /// Every number of a text that is known to be right: a tool result, or the person's own question.
    public mutating func add(text: String) {
        for token in NumberScan.tokens(in: text) {
            switch token.kind {
            case .clock(let value, _): clocks.append(value)
            case .duration(let value): add(minutes: value)
            case .date(let month, let day, let year):
                // Without a year any year fits; 2000 stands for that and has a 29 February.
                days.insert(DayKey(year: year ?? 2000, month: month, day: day))
            case .number(let readings, _):
                values += readings.map(\.value)
                knowsZero = knowsZero || readings.contains { $0.value == 0 }
            }
        }
    }

    func allows(_ token: NumberScan.Token) -> Bool {
        switch token.kind {
        case .clock(let time, let isTwelveHour):
            guard isStrict else { return true }
            return clocks.contains { known in
                Self.isRounding(Double(time.minutes), of: Double(known.minutes))
                    || isTwelveHour && Self.isRounding(Double((time.minutes + 720) % 1_440), of: Double(known.minutes))
            }
        case .duration(let value):
            return minutes.contains { Self.isRounding(value, of: abs($0)) }
        case .date(let month, let day, _):
            return days.contains { $0.month == month && $0.dayOfMonth == day }
        case .number(let readings, let hasUnit):
            return readings.contains { reading in
                // "2 nights", "3 tips": counting is not inventing. A measured value is.
                if reading.decimals == 0, reading.value <= 10, !(isStrict && hasUnit) { return true }
                if reading.decimals == 0, reading.value == 0 { return knowsZero }
                let half = 0.5 * pow(10, -Double(reading.decimals)) + 1e-9
                return values.contains { abs(abs($0) - reading.value) <= half }
            }
        }
    }

    /// The same minute, or what people say instead: the nearest 5, 10, 15 or 30 minutes.
    static func isRounding(_ said: Double, of known: Double) -> Bool {
        abs(said - known) <= 0.5 || [5.0, 10, 15, 30].contains { step in
            abs((known / step).rounded() * step - said) < 0.01
        }
    }
}

/// Every number the model writes must be a number we gave it, or a correct rounding of one.
/// Limit: it finds invented values, not a real number next to the wrong name. That is why the app shows the
/// facts behind an answer as chips.
public enum NumberGuard {
    /// The numbers in `reply` that come from nowhere, as written.
    public static func unknownNumbers(in reply: String, allowed: AllowedNumbers) -> [String] {
        NumberScan.tokens(in: reply, knownDays: allowed.isStrict ? allowed.days : nil)
            .filter { !allowed.allows($0) }.map(\.raw)
    }

    /// The simple form for a list of values: clock times and whole numbers up to 10 pass.
    public static func unknownNumbers(in reply: String, allowed: [Double]) -> [String] {
        unknownNumbers(in: reply, allowed: AllowedNumbers(values: allowed, minutes: allowed, isStrict: false))
    }
}

/// Finds numbers in English and German text.
enum NumberScan {
    struct Reading: Equatable { var value: Double; var decimals: Int }

    enum Kind: Equatable {
        /// `isTwelveHour`: written without am or pm, so 10:30 may be the evening.
        case clock(ClockTime, isTwelveHour: Bool)
        case duration(Double)
        case date(month: Int, day: Int, year: Int?)
        /// "7.500" can be 7500 or 7.5, so there can be two readings.
        case number([Reading], hasUnit: Bool)
    }

    struct Token: Equatable { var kind: Kind; var raw: String }

    /// Numeric dates like "22.12." look like decimals; they only count as dates when `knownDays` has them.
    static func tokens(in text: String, knownDays: Set<DayKey>? = nil) -> [Token] {
        var rest = digits(for: text)
        var found: [Token] = []

        func take(_ regex: NSRegularExpression, _ read: ([String?], String) -> Kind?) {
            let source = rest as NSString
            let blanked = NSMutableString(string: rest)
            for match in regex.matches(in: rest, range: NSRange(location: 0, length: source.length)) {
                let groups = (0..<match.numberOfRanges).map { index -> String? in
                    let range = match.range(at: index)
                    return range.location == NSNotFound ? nil : source.substring(with: range)
                }
                let end = match.range.location + match.range.length
                let tail = source.substring(from: end).prefix(24)
                guard let raw = groups[0], let kind = read(groups, String(tail)) else { continue }
                found.append(Token(kind: kind, raw: raw.trimmingCharacters(in: .whitespacesAndNewlines)))
                blanked.replaceCharacters(in: match.range, with: String(repeating: " ", count: match.range.length))
            }
            rest = blanked as String
        }

        take(isoDate) { groups, _ in date(groups[3], groups[2], groups[1]) }
        take(dayMonth) { groups, _ in date(groups[1], groups[2].flatMap(month), groups[3]) }
        take(monthDay) { groups, _ in date(groups[2], groups[1].flatMap(month), groups[3]) }
        if let knownDays {
            take(numericDate) { groups, _ in
                guard case .date(let month, let day, let year)? = date(groups[1], groups[2], groups[3]),
                      knownDays.contains(where: { $0.month == month && $0.dayOfMonth == day }) else { return nil }
                return .date(month: month, day: day, year: year)
            }
        }
        take(clock) { groups, tail in
            guard let hours = number(groups[1]), let minutes = number(groups[2]), minutes < 60 else { return nil }
            if tail.range(of: hourWord, options: [.regularExpression, .caseInsensitive]) != nil {
                return .duration(Double(hours * 60 + minutes))
            }
            return time(hours, minutes, suffix: groups[3])
        }
        take(dottedClock) { groups, _ in
            guard let hours = number(groups[1]), let minutes = number(groups[2]), minutes < 60 else { return nil }
            return time(hours, minutes, suffix: "uhr")
        }
        take(hourClock) { groups, _ in number(groups[1]).flatMap { time($0, 0, suffix: groups[2]) } }
        take(duration) { groups, _ in
            guard let hours = number(groups[1]), let minutes = number(groups[2]) else { return nil }
            return .duration(Double(hours * 60 + minutes))
        }
        take(plain) { groups, tail in
            guard let raw = groups[0] else { return nil }
            let hasUnit = tail.range(of: unit, options: [.regularExpression, .caseInsensitive]) != nil
            return .number(readings(raw), hasUnit: hasUnit)
        }
        return found
    }

    private static func number(_ text: String?) -> Int? { text.flatMap { Int($0) } }

    private static func readings(_ raw: String) -> [Reading] {
        var result: [Reading] = []
        if raw.range(of: #"^[1-9]\d{0,2}([.,]\d{3})+$"#, options: .regularExpression) != nil,
           let value = Double(raw.filter(\.isNumber)) {
            result.append(Reading(value: value, decimals: 0))
        }
        let dotted = raw.replacingOccurrences(of: ",", with: ".")
        if let value = Double(dotted) {
            result.append(Reading(value: value, decimals: dotted.split(separator: ".").dropFirst().first?.count ?? 0))
        }
        return result
    }

    private static func date(_ day: String?, _ month: String?, _ year: String?) -> Kind? {
        guard let day = number(day), let month = number(month) else { return nil }
        // 2000 is a leap year, so 29 February without a year is accepted.
        guard DayKey(String(format: "%04d-%02d-%02d", number(year) ?? 2000, month, day)) != nil else { return nil }
        return .date(month: month, day: day, year: number(year))
    }

    private static func time(_ hours: Int, _ minutes: Int, suffix: String?) -> Kind? {
        guard hours <= 24 else { return nil }
        let suffix = suffix?.lowercased() ?? ""
        if suffix.hasPrefix("p") { return .clock(ClockTime(minutes: (hours % 12 + 12) * 60 + minutes), isTwelveHour: false) }
        if suffix.hasPrefix("a") { return .clock(ClockTime(minutes: (hours % 12) * 60 + minutes), isTwelveHour: false) }
        return .clock(ClockTime(minutes: hours * 60 + minutes), isTwelveHour: hours <= 12)
    }

    private static func month(_ name: String) -> String? { months[name.lowercased()].map(String.init) }

    private static let months: [String: Int] = {
        let lists = [["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"],
                     ["jänner", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]]
        var result = ["januar": 1, "feber": 2]
        for list in lists { for (index, name) in list.enumerated() { result[name] = index + 1 } }
        return result
    }()

    // The patterns are fixed text, so building them can't fail at run time; the tests run every one of them.
    private static func regex(_ pattern: String, caseSensitive: Bool = false) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive])
    }

    // Month names with a capital letter only: "you may 3 times" is no date.
    private static let monthNames = months.keys.map { $0.prefix(1).uppercased() + $0.dropFirst() }.sorted { $0.count > $1.count }
        .joined(separator: "|")
    private static let isoDate = regex(#"(?<!\d)(\d{4})-(\d{2})-(\d{2})(?!\d)"#)
    private static let dayMonth = regex(#"(?<![\w.,:])(\d{1,2})(?:\.|st|nd|rd|th)?\s+(?:of\s+)?("# + monthNames + #")\b(?:\s+(\d{4})(?!\d))?"#, caseSensitive: true)
    private static let monthDay = regex(#"\b("# + monthNames + #")\s+(\d{1,2})(?:st|nd|rd|th)?(?![\d.,:]\d|\d)(?:,?\s+(\d{4})(?!\d))?"#, caseSensitive: true)
    private static let numericDate = regex(#"(?<![\w.,:])(\d{1,2})\.\s?(\d{1,2})\.(?:\s?(\d{4})(?!\d))?"#)
    private static let clock = regex(#"(?<![\w.,:])(\d{1,2}):(\d{2})(?::\d{2})?(?!\d)(?:\s?(am|pm|a\.m\.|p\.m\.)(?!\w))?"#)
    private static let dottedClock = regex(#"(?<![\w.,:])(\d{1,2})\.(\d{2})\s?Uhr\b"#)
    private static let hourClock = regex(#"(?<![\w.,:])(\d{1,2})\s?(am|pm|a\.m\.|p\.m\.|o'clock|o’clock|Uhr)(?!\w)"#)
    private static let duration = regex(#"(?<![\w.,:])(\d{1,3})\s?(?:h|hrs?|hours?|std\.?|stunden?)(?:\s|,|and|und)*?\s?(\d{1,2})\s?(?:m|min|mins|minutes?|minuten?)\b"#)
    private static let plain = regex(#"(?<![\w.,])(?:[1-9]\d{0,2}(?:[.,]\d{3})+(?!\d)|\d+(?:[.,]\d+)?)"#)
    private static let hourWord = #"^\s?(h|hrs?|hours?|std\.?|stunden?)\b"#
    private static let unit = #"^[\s\u00A0-]?(%|°|percent\b|prozent\b|h\b|hrs?\b|hours?\b|std\b|stunden?\b|m\b|mins?\b|minutes?\b|minuten?\b|s\b|sec\b|seconds?\b|sek\b|sekunden?\b|bpm\b|ms\b|kg\b|g\b|mg\b|km\b|kcal\b|ml\b|l\b|cm\b|points?\b|punkte?n?\b|years?\b|jahre?n?\b|degrees?\b|grad\b)"#

    // MARK: Numbers written as words

    /// "seventy-four" and "vierundsiebzig" become 74, so writing a number out doesn't get it past the check.
    /// Words up to ten are counting words and stay, except before a unit: "eight hours" is a measured value.
    static func digits(for text: String) -> String {
        guard text.range(of: anyNumberWord, options: [.regularExpression, .caseInsensitive]) != nil else { return text }
        var result = text
        for (regex, value) in [(englishWord, english), (germanWord, german), (smallWord, small)] {
            let source = result as NSString
            let output = NSMutableString(string: result)
            for match in regex.matches(in: result, range: NSRange(location: 0, length: source.length)).reversed() {
                let words = source.substring(with: match.range).lowercased()
                if let number = value(words) { output.replaceCharacters(in: match.range, with: String(number)) }
            }
            result = output as String
        }
        return result
    }

    private static let anyNumberWord = #"teen|ty\b|ty[- ]|eleven|twelve|zig|ßig|ssig|zehn|elf\b|zwölf|\b(?:two|three|four|five|six|seven|eight|nine|ten|zwei|drei|vier|fünf|sechs|sieben|acht|neun)\b"#
    private static let ones = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
    private static let teens = ["eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    private static let onesDE = ["ein", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun"]
    private static let teensDE = ["elf", "zwölf", "dreizehn", "vierzehn", "fünfzehn", "sechzehn", "siebzehn", "achtzehn", "neunzehn"]
    private static let tensDE = ["zwanzig", "dreißig", "vierzig", "fünfzig", "sechzig", "siebzig", "achtzig", "neunzig"]
    private static let englishWord: NSRegularExpression = {
        let ten = either(tens), one = either(ones), teen = either(teens)
        return regex(#"\b(?:\#(ten)(?:[- ]\#(one))?|\#(teen))\b"#)
    }()
    private static let germanWord: NSRegularExpression = {
        let ten = either(tensDE + ["dreissig"]), one = either(onesDE), teen = either(teensDE)
        return regex(#"\b(?:(?:\#(one)und)?\#(ten)|\#(teen))\b"#)
    }()

    /// From two to ten. "One hour" and "eine Stunde" are ways of speaking.
    private static let smallWord = regex(#"\b"# + either(ones.dropFirst() + ["ten"] + onesDE.dropFirst() + ["zehn"]) + #"\b(?="# + unit.dropFirst() + ")")

    private static func small(_ word: String) -> Int? {
        if ["ten", "zehn"].contains(word) { return 10 }
        return (ones.firstIndex(of: word) ?? onesDE.firstIndex(of: word)).map { $0 + 1 }
    }

    private static func either(_ words: [String]) -> String { "(?:" + words.joined(separator: "|") + ")" }

    private static func english(_ words: String) -> Int? {
        if let index = teens.firstIndex(of: words) { return index + 11 }
        let parts = words.split(whereSeparator: { $0 == "-" || $0 == " " }).map(String.init)
        guard let first = parts.first, let ten = tens.firstIndex(of: first) else { return nil }
        return (ten + 2) * 10 + (parts.dropFirst().first.flatMap(ones.firstIndex(of:)).map { $0 + 1 } ?? 0)
    }

    private static func german(_ words: String) -> Int? {
        if let index = teensDE.firstIndex(of: words) { return index + 11 }
        let words = words.replacingOccurrences(of: "dreissig", with: "dreißig")
        guard let ten = tensDE.firstIndex(where: { words.hasSuffix($0) }) else { return nil }
        let one = onesDE.firstIndex { words == $0 + "und" + tensDE[ten] }
        return (ten + 2) * 10 + (one.map { $0 + 1 } ?? 0)
    }
}
