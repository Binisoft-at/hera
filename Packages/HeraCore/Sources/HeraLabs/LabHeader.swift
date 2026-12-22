import Foundation
import HeraBase

/// Day, laboratory and fasting state from the top of a report. Birth dates are recognised to be thrown away.
struct LabHeader {
    enum Label: Int, Comparable {
        case collected, received, reported, none
        static func < (a: Label, b: Label) -> Bool { a.rawValue < b.rawValue }
    }

    struct FoundDate: Equatable {
        var day: DayKey
        var time: ClockTime?
        var label: Label = .none
        /// "03/04/2031" is March or April.
        var other: DayKey?
        /// Where it stands in the report.
        var line = 0
    }

    var dates: [FoundDate] = []
    var lab: String?
    var fasting: Bool?

    private static let months: [String: Int] = {
        let names = [["jan", "jän", "jänner", "januar", "january"], ["feb", "feber", "februar", "february"], ["mär", "mar", "mrz", "märz", "maerz", "march"],
                     ["apr", "april"], ["mai", "may"], ["jun", "juni", "june"], ["jul", "juli", "july"], ["aug", "august"],
                     ["sep", "sept", "september"], ["okt", "oct", "oktober", "october"], ["nov", "november"], ["dez", "dec", "dezember", "december"]]
        return Dictionary(names.enumerated().flatMap { index, list in list.map { ($0, index + 1) } }, uniquingKeysWith: { first, _ in first })
    }()

    private static let date = Pattern(
        #"(?<![\d.])(?:(\d{1,2})\.\s?(\d{1,2})\.\s?(\d{4}|\d{2})(?!\d)|(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)|(\d{1,2})/(\d{1,2})/(\d{4}|\d{2})(?!\d)"#
        + #"|(\d{1,2})[.\s-]{1,2}(\p{L}{3,9})\.?[\s-](\d{4})(?!\d)|(\p{L}{3,9})\.?\s(\d{1,2}),?\s(\d{4})(?!\d))"#)
    private static let time = Pattern(#"^[\s,;|T]*(?:um\s*|at\s*)?([01]?\d|2[0-3]):([0-5]\d)"#)
    private static let labels = Pattern(
        #"(\bgeb\w*\.?|\bbirth\w*|\bdob\b|^\s*name\b|\bname\s*:|\bpatient\w*)|((?:blut|proben?)?-?(?:ab|ent)nahme\w*|collect\w*|drawn|specimen date|sample date|sampled)"#
        + #"|((?:proben?|material)?-?eingang\w*|receiv\w*|eingelangt)|(befund\w*|ausgang\w*|report\w*|validier\w*|freigabe\w*|gedruckt|\bdruck\w*|printed|erstellt)"#,
        ignoringCase: true)
    private static let labWords = Pattern(
        #"\b(?:Labor|Labore|Laboratorium|Laboratories|Laboratory|Labs?|Labormedizin|Diagnostik|Diagnostics|Diagnostikzentrum)\b|labor(?:gemeinschaft|zentrum)"#, ignoringCase: true)
    private static let notALab = Pattern(#"\d|labor(?:befund|wert|nummer|arzt|bericht|untersuchung)|befund|report|result|:\s*$"#, ignoringCase: true)
    private static let labLabel = Pattern(#"^(?:Labor|Laboratory|Lab|Laboratorium)\s*:\s*(.{3,60})$"#, ignoringCase: true)
    private static let notFasting = Pattern(#"nicht\s+nüchtern|non-?\s?fasting|not fasting|nüchtern\s*:?\s*nein|fasting\s*:?\s*no\b"#, ignoringCase: true)
    private static let isFasting = Pattern(#"nüchtern(?:\s*:?\s*ja)?\s*$|fasting(?:\s*:?\s*yes)?\s*$|patient\w*\s+nüchtern"#, ignoringCase: true)
    /// How far down the name of the laboratory is looked for.
    private static let topLines = 15

    /// `isResult` says which lines were read as results; their dates and words don't count.
    init(_ lines: [String], isResult: (Int) -> Bool) {
        // Labels without a date wait for the dates in the next line, in the same order.
        var waiting: [Label?] = []
        for (index, raw) in lines.enumerated() where !isResult(index) {
            let line = LabText.clean(raw)
            guard !line.isEmpty else { continue }
            let labels = LabHeader.labels.all(in: line).map { match -> (start: String.Index, label: Label?) in
                let label: Label? = match.groups[1] != nil ? nil : match.groups[2] != nil ? .collected : match.groups[3] != nil ? .received : .reported
                return (match.range.lowerBound, label)
            }
            let found = LabHeader.matches(in: line)
            for (position, var match) in found.enumerated() {
                let label: Label? = if let before = labels.last(where: { $0.start < match.start }) { before.label }
                    else if labels.isEmpty, waiting.count == found.count || waiting.count == 1 { waiting[min(position, waiting.count - 1)] }
                    else { Label.none }
                // A birth date goes nowhere, not even into a list of suggestions.
                guard let label else { continue }
                match.date.label = label
                match.date.line = index
                dates.append(match.date)
            }
            waiting = found.isEmpty ? labels.map(\.label) : []
            if lab == nil { lab = LabHeader.labName(line, isTop: index < LabHeader.topLines) }
            if fasting == nil, !LabNumbers.any.matches(line) {
                fasting = LabHeader.notFasting.matches(line) ? false : LabHeader.isFasting.matches(line) ? true : nil
            }
        }
    }

    private static func labName(_ line: String, isTop: Bool) -> String? {
        if let name = labLabel.first(in: line)?.groups[1] { return name.trimmingCharacters(in: .whitespaces) }
        guard isTop, line.count <= 60, labWords.matches(line), !notALab.matches(line) else { return nil }
        return line.components(separatedBy: "  ").first { labWords.matches($0) }?.trimmingCharacters(in: .whitespaces)
    }

    /// "Abnahme", "Befund", "geb.": such words stand at the top of a report, beside or above their dates.
    static func hasLabel(_ text: String) -> Bool { labels.matches(text) }

    static func dates(in text: String) -> [FoundDate] { matches(in: text).map(\.date) }

    private static func matches(in line: String) -> [(start: String.Index, date: FoundDate)] {
        date.all(in: line).compactMap { match in
            let g = match.groups
            func number(_ index: Int) -> Int? { g[index].flatMap(Int.init) }
            func year(_ index: Int) -> Int? { number(index).map { $0 < 100 ? 2000 + $0 : $0 } }
            var found: FoundDate?
            if let d = number(1), let m = number(2), let y = year(3) {
                found = day(y, m, d).map { FoundDate(day: $0) }
            } else if let y = number(4), let m = number(5), let d = number(6) {
                found = day(y, m, d).map { FoundDate(day: $0) }
            } else if let a = number(7), let b = number(8), let y = year(9) {
                let dayFirst = day(y, b, a), monthFirst = day(y, a, b)
                found = (dayFirst ?? monthFirst).map { FoundDate(day: $0, other: dayFirst != nil && a != b ? monthFirst : nil) }
            } else if let d = number(10), let m = g[11].flatMap({ months[$0.lowercased()] }), let y = number(12) {
                found = day(y, m, d).map { FoundDate(day: $0) }
            } else if let m = g[13].flatMap({ months[$0.lowercased()] }), let d = number(14), let y = number(15) {
                found = day(y, m, d).map { FoundDate(day: $0) }
            }
            guard var result = found else { return nil }
            if let clock = time.first(in: String(line[match.range.upperBound...])), let h = clock.groups[1].flatMap({ Int($0) }), let min = clock.groups[2].flatMap({ Int($0) }) {
                result.time = ClockTime(minutes: h * 60 + min)
            }
            return (match.range.lowerBound, result)
        }
    }

    /// Only days that exist and years a lab report can have.
    private static func day(_ year: Int, _ month: Int, _ day: Int) -> DayKey? {
        guard (1950...2200).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        let key = DayKey(year: year, month: month, day: day)
        return key.month == month && key.dayOfMonth == day ? key : nil
    }
}

/// Samples that stand one below the other: a date, its rows, the next date, its rows. Each row belongs to its own date, else old values
/// would be saved under a new day.
struct LabSamples {
    struct Part {
        /// Dates without a row between them are one heading; the newest of them counts.
        var date: LabHeader.FoundDate
        /// Lines of the rows.
        var rows: [Int] = []
        /// All lines that belong to it, with the name of the laboratory and the fasting state.
        var lines: Range<Int>
        /// The heading has several dates.
        var hasSeveralDates = false
    }

    /// Newest first, one per day. Empty when the dates say nothing about the rows.
    private(set) var parts: [Part] = []

    /// `dates` with the same label, and `rows`, both in the order of the report.
    init(_ dates: [LabHeader.FoundDate], rows found: [(line: Int, markerId: String?)]) {
        let rows = found.map(\.line)
        guard let first = dates.first, let last = dates.last, let firstRow = rows.first, let lastRow = rows.last else { return }
        // Some reports print the date below the values.
        let isBelow = firstRow < first.line && lastRow < last.line
        var headings: [Part] = []
        for date in dates {
            if let index = headings.indices.last, !rows.contains(where: { headings[index].lines.upperBound <= $0 && $0 < date.line }) {
                if date.day != headings[index].date.day { headings[index].hasSeveralDates = true }
                if date.day > headings[index].date.day { headings[index].date = date }
                headings[index].lines = headings[index].lines.lowerBound..<date.line + 1
            } else {
                headings.append(Part(date: date, lines: date.line..<date.line + 1))
            }
        }
        for row in rows {
            let index = isBelow ? headings.firstIndex { $0.lines.lowerBound > row } : headings.lastIndex { $0.lines.lowerBound < row }
            headings[index ?? (isBelow ? headings.count - 1 : 0)].rows.append(row)
        }
        var end = 0
        for var part in headings {
            guard let last = part.rows.last else { continue }
            part.lines = end..<(isBelow ? max(last + 1, part.lines.upperBound) : last + 1)
            end = part.lines.upperBound
            // Every page of a report repeats its date.
            if let index = parts.firstIndex(where: { $0.date.day == part.date.day }) {
                parts[index].rows += part.rows
                parts[index].hasSeveralDates = parts[index].hasSeveralDates || part.hasSeveralDates
            } else {
                parts.append(part)
            }
        }
        parts.sort { $0.date.day > $1.date.day }
        // The days of approval and printing can differ from page to page. Only a test that comes back shows a second sample then.
        if first.label >= .reported {
            let tests = parts.map { part in Set(found.filter { part.rows.contains($0.line) }.compactMap(\.markerId)) }
            if Set(tests.joined()).count == tests.map(\.count).reduce(0, +) { parts = [] }
        }
    }
}
