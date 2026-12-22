import Foundation
import HeraBase

/// The parts of one line as they are printed. Filled by the table reader, and by the person on the review screen.
public struct LabCells: Codable, Equatable, Sendable {
    public var name: String
    /// With sign and mark if the report prints them there: "<0,5", "5,9 H", "negativ".
    public var value: String
    public var unit: String
    /// "3,5 - 5,1", "bis 5,0", "<0,5".
    public var range: String

    public init(name: String = "", value: String = "", unit: String = "", range: String = "") {
        self.name = name
        self.value = value
        self.unit = unit
        self.range = range
    }
}

/// What one line says, before anybody confirmed it.
struct LabReading {
    var result: LabResult
    var confidence: Double
    var cells: LabCells
    /// False for a line that is no result at all: a heading, an address, a sentence.
    var looksLikeResult: Bool
}

/// Reads one line of a report. It never decides silently: whatever could be read in two ways costs confidence and gets an issue.
struct LabLineReader {
    let library: LabLibrary
    let sex: BiologicalSex?
    let decimal: LabDecimalSign
    let makeID: () -> UUID

    // MARK: Patterns

    private static let num = LabNumbers.pattern
    private static let highMark = Pattern(#"^(?:\+{1,3}|\([+H]\)|H{1,2}|[↑▲↗]+|(?i:hoch|erhöht|high))$"#)
    /// Only the capital L. A small one is a misread 1: "5,2l".
    private static let lowMark = Pattern(#"^(?:-{1,3}|\([-L]\)|L{1,2}|[↓▼↘]+|(?i:niedrig|erniedrigt|low))$"#)
    private static let unclearMark = Pattern(#"^(?:\*{1,3}|!{1,3}|A|\(\*\))$"#)
    static let textResult = Pattern(
        #"(?<![\w])(negativ|positiv|negative|positive|neg\.?|pos\.?|nicht nachweisbar|n\.\s?[nb]\.|not detected|grenzwertig|borderline|zu wenig Material|"#
        + #"kein Material|Material fehlt|nicht (?:bestimmt|durchgeführt|auswertbar|messbar)|insufficient|not performed|"#
        + #"unauffällig|folgt|pending|hämolytisch|haemolyzed|hemolyzed|(?:s\.|siehe)\s?(?:kommentar|bemerkung|text)|1\s?:\s?\d+)(?![\w:])"#, ignoringCase: true)
    /// "1:80" is a dilution, not the number 1.
    private static let titer = Pattern(#"^[<>]?\s*1\s?:\s?\d+(?![\d:])"#)
    private static let hemolysis = Pattern(#"h(?:ä|ae|a|e)moly|\balte Probe"#, ignoringCase: true)
    private static let urineWords = Pattern(#"\b(?:i\.?\s?U\.?|im\s+(?:Urin|Harn)|in urine)(?=\s|$)"#, ignoringCase: true)
    private static let specimenWords = Pattern(
        #"\b(?:i\.\s?[SPB]\.|im\s+(?:Serum|Plasma|Blut|Vollblut)|\d\.\s*Gen(?:eration|\.)?)(?=\s|$)"#, ignoringCase: true)
    /// The year of the formula must not become the value: "eGFR nach CKD-EPI 2021 97 ml/min".
    private static let formulaYear = Pattern(#"(CKD-?\s?EPI|MDRD)[\s,]*(?:2009|2012|2021)(?![\w.,])"#, ignoringCase: true)
    private static let kidneyFormula = Pattern(#"\b(?:nach\s+|n\.\s*)?(?:CKD-?\s?EPI|MDRD)\b"#, ignoringCase: true)
    /// "unter 5" and "ca. 5" where the value is expected.
    private static let wordSigns = [
        (Pattern(#"^\s*(?:unter|kleiner(?: als)?|weniger als|less than|below)\s+(?=\d)"#, ignoringCase: true), "<"),
        (Pattern(#"^\s*(?:über|größer(?: als)?|mehr als|greater than|more than|above)\s+(?=\d)"#, ignoringCase: true), ">"),
        (Pattern(#"^\s*(?:ca\.?|etwa|approx\.?|about)\s*(?=\d)"#, ignoringCase: true), "~"),
    ]
    /// "12O", "122,O", "94S,3": a letter where a digit was printed.
    private static let misreadDigit = Pattern(#"^(?:[OolISB|]+[\d.,]*|[.,]\p{L}.*)$"#)
    /// The first digit stands right behind a letter, a point or a comma: "l20", "l,02".
    private static let gluedInFront = Pattern(#"^\D*[\p{L}.,]\d"#)
    /// Numbers that text recognition broke: "28, 0", "1,S", "0,l0", "1B,0", "091".
    private static let brokenNumber = Pattern(#"\d[.,]\s+\d|(?<![\d.,])0\d|\d[.,]?[OolISB|](?!\p{L})|(?<![\p{L}\d])[OolISB|][.,]?\d"#)
    /// "4 8 - 19,5": two bare numbers in a line that otherwise prints decimals are one number that lost its comma.
    private static let bareNeighbours = Pattern(#"(?<![\d.,])\d+ \d+(?![\d]|[.,]\d)"#)
    private static let decimals = Pattern(#"\d[.,](\d+)"#)
    private static let numbering = Pattern(#"^\s*\d{1,3}[.)]?\s+(?=\p{L})"#)
    private static let wordsInBrackets = Pattern(#"^\s*\([^)\d]*\)"#)
    private static let target = Pattern(#"\b(?:Ziel(?:wert|bereich)?|optimal|target|goal)\b.*$"#, ignoringCase: true)
    private static let dates = Pattern(#"(?<![\d.,])(?:\d{1,2}\.\d{1,2}\.(?:\d{4}|\d{2})(?!\d)|\d{4}-\d\d-\d\d|\d{1,2}/\d{1,2}/\d{4})(?:\s+\d{1,2}:\d\d(?!\d))?"#)
    /// "25-OH", "1,25-OH": a number that belongs to the name.
    private static let numberInName = Pattern(#"(?<!\S)\d+(?:,\d+)*-(?=\p{L})\S*"#)
    private static let leaders = Pattern(#"\.{3,}|_{2,}|[|¦]|\(\s*\)|\[\s*\]"#)
    /// "245 000": three zeros never stand alone. Other groups after a space could be two values.
    private static let spacedThousands = Pattern(#"(?<![\d.,])(\d{1,3}) 000(?![\d.,])"#)
    private static let gluedUnit = Pattern(#"(?<=\d)(?=(?:[A-Za-zµμ]{1,5}\s*/\s*[A-Za-zµμ1]|(?:fl|fL|pg|sec|sek|Sek|s)(?!\w)))"#)
    private static let bullet = Pattern(#"^[\s*•·\-]+(?=\p{L})"#)
    private static let samplePrefix = Pattern(#"^\W*(?:S|P|B|EB|HB)[-:.]\s*"#)
    private static let brackets = Pattern(#"\([^)]*\)"#)
    private static let letterOrDigit = Pattern(#"[\p{L}\p{N}]"#)
    private static let threeLetters = Pattern(#"\p{L}{3,}"#)

    private static let sexedRange = Pattern(
        #"(?:^|[\s(;,/])(m|w|f|♂|♀|männer|frauen|men|women|male|female|männl\.?|weibl\.?)\s*[:.]?\s*((?:<=?|>=?|bis|ab)?\s*"#
        + num + #"(?:\s*(?:-|bis)\s*"# + num + #")?)"#, ignoringCase: true)
    /// "bis 12O" must not become the limit 12.
    private static let endOfNumber = #"(?!\w|[.,]\w)"#
    private static let closedRange = Pattern(#"(?<![\w.,])("# + num + #")\s*(?:-|bis|to|\.{2,3}|…)\s*("# + num + ")" + endOfNumber, ignoringCase: true)
    private static let upperLimit = Pattern(#"(<=|<|(?<!\p{L})bis(?:\s+zu)?|(?<!\p{L})unter|(?<!\p{L})up to|(?<!\p{L})below)\s*("# + num + ")" + endOfNumber, ignoringCase: true)
    private static let lowerLimit = Pattern(#"(>=|>|(?<!\p{L})ab|(?<!\p{L})über|(?<!\p{L})mind\.|(?<!\p{L})above|(?<!\p{L})from)\s*("# + num + ")" + endOfNumber, ignoringCase: true)
    /// "3,5-5,1 …" or "3,5 bis 5,1 …" at the start, where the value should be.
    private static let rangeFirst = Pattern("^" + num + #"\s*(?:-|bis|to|\.{2,3}|…)\s*"# + num + #"(?=\s|$)(?!\s*-\s*\d)"#, ignoringCase: true)
    /// "27   bis 50": the gap between two columns shows that 27 is the value and 50 its limit.
    private static let limitInNextColumn = Pattern(#"(?<=\d)(?:\s{2,}|\s*[|¦]\s*)bis (?=\d)"#, ignoringCase: true)
    /// "13,1 - 13,5-17,2": the first hyphen is the mark for "low".
    private static let valueWithLowMark = Pattern("^" + num + #"\s+-\s+(?:"# + num + #"\s*-\s*"# + num + "|[<>])")
    private static let valueFirst = Pattern(#"^((?:[^\s\d<>~]{1,3}\s+)?)(<=|>=|<|>|~)?\s*("# + num + #")(\S*)"#)
    private static let anyValue = Pattern(#"(<=|>=|<|>|~)?\s*("# + num + #")(\S*)"#)
    private static let numberAtEnd = Pattern("(" + num + #")\s*$"#)

    private static func mark(_ token: String) -> LabMark? {
        highMark.matches(token) ? .high : lowMark.matches(token) ? .low : unclearMark.matches(token) ? .unclear : nil
    }

    // MARK: Whole line

    /// "1.234" that isn't plausible is read the other way round if that fits. Both readings keep the question.
    func read(_ raw: String, urine: Bool = false) -> LabReading {
        let reading = readOnce(raw, urine: urine)
        guard reading.result.issues.contains(.ambiguousSeparator), reading.result.issues.contains(.implausible) else { return reading }
        let other = LabLineReader(library: library, sex: sex, decimal: decimal.other, makeID: makeID).readOnce(raw, urine: urine)
        return other.result.value != nil && !other.result.issues.contains(.implausible) ? other : reading
    }

    private func readOnce(_ raw: String, urine: Bool) -> LabReading {
        var line = LabLineReader.bullet.replacing(in: LabText.clean(raw), with: "")
        line = LabLineReader.formulaYear.replacing(in: line, with: "$1")
        line = LabLineReader.limitInNextColumn.replacing(in: line, with: " <= ")
        var known = matchName(line)
        if known == nil, let unnumbered = matchName(LabLineReader.numbering.replacing(in: line, with: "")) { known = unnumbered }
        let name = known.map { (printed: $0.printed, rest: $0.rest) } ?? LabLineReader.unknownName(line)
        var facts = Facts(raw: raw, printedName: name.printed)
        facts.markerId = known?.id
        var rest = name.rest
        if known == nil { facts.issues.append(.unknownMarker) }

        rest = LabLineReader.dates.replacing(in: rest, with: " ")
        if urine || LabLineReader.urineWords.matches(rest) {
            rest = LabLineReader.urineWords.replacing(in: rest, with: " ")
            moveToUrine(&facts)
        }
        rest = LabLineReader.specimenWords.replacing(in: rest, with: " ")
        rest = LabLineReader.kidneyFormula.replacing(in: rest, with: " ")
        if let brackets = LabLineReader.wordsInBrackets.first(in: rest), !LabUnitText.anyUnit.matches(brackets.groups[0] ?? "") {
            // "(enzymatisch)", but not "(g/dl)".
            rest.removeSubrange(brackets.range)
        }
        if let target = LabLineReader.target.first(in: rest) {
            // A goal is not the reference range. "LDL <116" as a goal would turn 128 into "above range".
            facts.note = target.groups[0]?.trimmingCharacters(in: .whitespaces)
            rest.removeSubrange(target.range)
        }
        if LabLineReader.numberInName.matches(rest) {
            rest = LabLineReader.numberInName.replacing(in: rest, with: " ")
            facts.issues.append(.wordsBeforeValue)
        }
        rest = LabLineReader.spacedThousands.replacing(in: rest, with: "$1000")
        rest = LabLineReader.gluedUnit.replacing(in: rest, with: " ")

        // Units first, because they contain digits.
        for (words, sign) in LabLineReader.wordSigns { rest = words.replacing(in: rest, with: sign) }
        let unitMatches = LabUnitText.anyUnit.all(in: rest)
        let units = unitMatches.compactMap { $0.groups[0]?.trimmingCharacters(in: .whitespaces) }
        facts.unit = units.first { unit in facts.markerId.map { library.unit(unit, of: $0) != nil } ?? false } ?? units.first
        facts.pairs = unitMatches.compactMap { match in
            guard let number = LabLineReader.numberAtEnd.first(in: String(rest[..<match.range.lowerBound]))?.groups[1], let unit = match.groups[0] else { return nil }
            return (number, unit)
        }
        rest = LabUnitText.anyUnit.replacing(in: rest, with: "  ")
        rest = LabLineReader.leaders.replacing(in: rest, with: " ")
        // "27 U/l bis 50": where the unit stood is a gap now.
        rest = LabLineReader.limitInNextColumn.replacing(in: rest, with: " <= ")
        let body = rest.trimmingCharacters(in: CharacterSet(charactersIn: " :="))
        readBody(body, into: &facts)
        if LabLineReader.isBroken(body) { facts.dropLimits() }
        if let sign = facts.sign, sign != "~", facts.range?.text == nil, !facts.issues.contains(.severalNumbers), !facts.pairs.contains(where: { $0.number == facts.value }) {
            // "CRP mg/l <5": without a second number nobody can tell.
            facts.issues.append(.valueOrLimit)
        }

        let hasShape = !units.isEmpty && facts.value != nil
        let isShort = facts.value != nil || facts.text != nil || LabText.words(rest).count <= 2
        return finish(facts, looksLikeResult: facts.markerId == nil ? hasShape : isShort || LabNumbers.any.matches(rest))
    }

    /// Everything after the name, without units.
    private func readBody(_ body: String, into facts: inout Facts) {
        if let titer = LabLineReader.titer.first(in: body)?.groups[0] {
            facts.text = titer
            return
        }
        let startsWithRange = LabLineReader.rangeFirst.first(in: body).map { isRising($0.groups[0] ?? "") } ?? false
        if !startsWithRange || LabLineReader.valueWithLowMark.matches(body), let match = LabLineReader.valueFirst.first(in: body) {
            readValueFirst(body, match, into: &facts)
            return
        }
        // Range or words come first; what is left is the value.
        let range = readRange(body)
        guard let match = LabLineReader.anyValue.first(in: range.rest) else {
            facts.text = LabLineReader.textResult.first(in: facts.raw)?.groups[1]
            if facts.text == nil { facts.issues.append(.valueMissing) }
            // Without a value the "range" can be anything, so it is only offered as text for the edit form.
            facts.rangeText = range.text ?? ""
            return
        }
        facts.take(range)
        facts.value = match.groups[2]
        facts.sign = match.groups[1]
        if let glued = match.groups[3], !glued.isEmpty {
            facts.mark = LabLineReader.mark(glued)
            if facts.mark == nil, LabLineReader.misreadDigit.matches(glued) { facts.isMisread = true }
        }
        if LabLineReader.gluedInFront.matches(range.rest) { facts.isMisread = true }
        if LabNumbers.any.all(in: range.rest).count > 1 {
            facts.issues.append(.severalNumbers)
        } else {
            let before = String(range.rest[..<match.range.lowerBound])
            // A sign that isn't directly at the number may belong to it.
            if LabLineReader.threeLetters.matches(before) || facts.sign == nil && before.contains(where: { "<>".contains($0) }) {
                facts.issues.append(.wordsBeforeValue)
            }
        }
        let after = LabText.words(String(range.rest[match.range.upperBound...]))
        facts.mark = facts.mark ?? after.lazy.compactMap(LabLineReader.mark).first
            ?? LabText.words(String(range.rest[..<match.range.lowerBound])).lazy.compactMap(LabLineReader.mark).first
    }

    private func readValueFirst(_ body: String, _ match: Pattern.Match, into facts: inout Facts) {
        facts.value = match.groups[3]
        facts.sign = match.groups[2]
        facts.mark = LabLineReader.mark((match.groups[1] ?? "").trimmingCharacters(in: .whitespaces))
        var tail = String(body[match.range.upperBound...])
        if let glued = match.groups[4], !glued.isEmpty {
            if let mark = LabLineReader.mark(glued) {
                facts.mark = facts.mark ?? mark
            } else {
                if LabLineReader.misreadDigit.matches(glued) {
                    facts.isMisread = true
                } else if glued.first?.isLetter == true {
                    facts.issues.append(.wordsBeforeValue)
                }
                tail = glued + tail
            }
        }
        var words = LabText.words(tail)
        var hyphenFirst = false
        if let first = words.first, let mark = LabLineReader.mark(first) {
            hyphenFirst = first == "-"
            facts.mark = facts.mark ?? mark
            words.removeFirst()
            tail = words.joined(separator: " ")
        }
        let range = readRange(tail)
        let numbers = LabNumbers.any.all(in: range.rest)
        if range.text == nil {
            if hyphenFirst, numbers.count == 1 {
                // "Kalium 3,5 - 5,1": only a range that isn't rising, or one with something glued to it.
                facts.rangeText = (facts.value ?? "") + " - " + tail
                facts.value = nil
                facts.sign = nil
                facts.mark = nil
                facts.issues.append(.valueMissing)
                return
            }
            if !numbers.isEmpty { facts.issues.append(numbers.count == 1 && hasSameValueInAnotherUnit(facts) ? .unreadRemainder : .severalNumbers) }
        } else if !range.isSexed {
            let before = numbers.filter { $0.range.lowerBound < range.position }.count
            if before > 0 { facts.issues.append(before == 1 && hasSameValueInAnotherUnit(facts) ? .unreadRemainder : .severalNumbers) }
            // "135 mmol/l bis 145 mmol/l 141": with two units the first number can be a limit as well.
            if numbers.count > before { facts.issues.append(facts.pairs.count > 1 ? .severalNumbers : .earlierValuesIgnored) }
        } else if range.needsSex {
            facts.issues.append(.rangeNeedsSex)
        }
        // "CRP <0,5 0,9": the limit can be the range and the bare number the value.
        if facts.sign != nil, facts.sign != "~", range.text == nil, !numbers.isEmpty, !facts.issues.contains(.severalNumbers) {
            facts.issues.append(.severalNumbers)
        }
        facts.take(range)
        facts.mark = facts.mark ?? LabText.words(range.rest).lazy.filter { $0 != "-" }.compactMap(LabLineReader.mark).first
    }

    private static func isBroken(_ text: String) -> Bool {
        brokenNumber.matches(text) || bareNeighbours.matches(text) && decimals.matches(text)
    }

    private func isRising(_ text: String) -> Bool {
        let limits = LabNumbers.any.all(in: text).compactMap { $0.groups[0].flatMap { LabNumbers.read($0, decimal)?.value } }
        return limits.count == 2 && limits[0] < limits[1]
    }

    /// "5,3 % (34 mmol/mol)": the same result in a second unit, which nobody has to check.
    private func hasSameValueInAnotherUnit(_ facts: Facts) -> Bool {
        guard let id = facts.markerId, let unit = facts.unit, let value = facts.value.flatMap({ LabNumbers.read($0, decimal)?.value }),
              let first = library.canonical(value, unit: unit, of: id) else { return false }
        return facts.pairs.contains { number, other in
            guard LabUnitText.key(other) != LabUnitText.key(unit), let value = LabNumbers.read(number, decimal)?.value,
                  let second = library.canonical(value, unit: other, of: id) else { return false }
            return first.markerId == second.markerId && abs(first.value - second.value) <= 0.03 * abs(first.value)
        }
    }

    // MARK: Cells of a table or of the edit form

    /// `markerId` is what the person chose; nil = find it by the name. With `isConfirmed` a person typed it.
    func read(_ cells: LabCells, raw: String, markerId: String? = nil, urine: Bool = false, isConfirmed: Bool = false) -> LabReading {
        let reading = readOnce(cells, raw: raw, markerId: markerId, urine: urine, isConfirmed: isConfirmed)
        guard reading.result.issues.contains(.ambiguousSeparator), reading.result.issues.contains(.implausible) else { return reading }
        let other = LabLineReader(library: library, sex: sex, decimal: decimal.other, makeID: makeID)
            .readOnce(cells, raw: raw, markerId: markerId, urine: urine, isConfirmed: isConfirmed)
        return other.result.value != nil && !other.result.issues.contains(.implausible) ? other : reading
    }

    private func readOnce(_ cells: LabCells, raw: String, markerId: String?, urine: Bool, isConfirmed: Bool) -> LabReading {
        let name = LabLineReader.bullet.replacing(in: LabText.clean(cells.name), with: "")
        var facts = Facts(raw: raw, printedName: name)
        // A person who chose no marker wants the line as printed.
        facts.markerId = markerId ?? (isConfirmed ? nil : library.id(forKey: LabText.key(name)) ?? matchName(name).flatMap { match in
            // "Glucose nüchtern (NaF)": words behind a known name are fine, numbers are not.
            LabNumbers.any.matches(match.rest) ? nil : match.id
        })
        if facts.markerId == nil { facts.issues.append(.unknownMarker) }
        if markerId == nil, urine || LabLineReader.urineWords.matches(name) { moveToUrine(&facts) }

        let unit = LabText.clean(cells.unit)
        facts.unit = unit.isEmpty ? nil : unit
        var value = LabLineReader.gluedUnit.replacing(in: LabLineReader.spacedThousands.replacing(in: LabText.clean(cells.value), with: "$1000"), with: " ")
        if let inside = LabUnitText.anyUnit.first(in: value), let text = inside.groups[0]?.trimmingCharacters(in: .whitespaces) {
            facts.unit = facts.unit ?? text
            value.removeSubrange(inside.range)
        }
        if LabLineReader.titer.matches(value) {
            facts.text = value
        } else if let match = LabLineReader.anyValue.first(in: value) {
            facts.value = match.groups[2]
            facts.sign = match.groups[1]
            let around = LabText.words(String(value[..<match.range.lowerBound])) + [match.groups[3] ?? ""] + LabText.words(String(value[match.range.upperBound...]))
            let extra = around.filter { !$0.isEmpty }
            facts.mark = extra.lazy.compactMap(LabLineReader.mark).first
            facts.isMisread = LabLineReader.misreadDigit.matches(match.groups[3] ?? "") && facts.mark == nil
                || LabLineReader.gluedInFront.matches(value)
            if LabNumbers.any.all(in: value).count > 1 {
                facts.issues.append(.severalNumbers)
            } else if extra.contains(where: { LabLineReader.mark($0) == nil && LabLineReader.letterOrDigit.matches($0) }) {
                facts.issues.append(.unreadRemainder)
            }
        } else if LabLineReader.letterOrDigit.matches(value) {
            facts.text = value
        } else {
            facts.issues.append(.valueMissing)
        }
        let rangeText = LabUnitText.anyUnit.replacing(in: LabLineReader.gluedUnit.replacing(in: LabText.clean(cells.range), with: " "), with: " ")
        let range = readRange(LabLineReader.target.replacing(in: rangeText, with: ""))
        facts.take(range)
        if LabLineReader.isBroken(rangeText) { facts.dropLimits() }
        if range.needsSex { facts.issues.append(.rangeNeedsSex) }
        facts.rangeText = cells.range
        facts.mark = facts.mark ?? LabText.words(range.rest).lazy.filter { $0 != "-" }.compactMap(LabLineReader.mark).first
        var reading = finish(facts, looksLikeResult: facts.markerId != nil || facts.value != nil && facts.unit != nil, isConfirmed: isConfirmed)
        reading.cells = cells
        return reading
    }

    // MARK: Name

    /// The longest run of words from the start whose name is known. A name never swallows a sign: "CRP < 0,5" must keep its "<".
    func matchName(_ line: String) -> (id: String, printed: String, rest: String)? {
        let words = LabText.words(line)
        for count in stride(from: min(words.count, 8), to: 0, by: -1) {
            guard !words[..<count].contains(where: { $0.first == "<" || $0.first == ">" || $0.first == "~" }) else { continue }
            let last = words[count - 1]
            guard last == "%" || last == "#" || LabLineReader.letterOrDigit.matches(last) else { continue }
            let printed = words[..<count].joined(separator: " ")
            var forms = [printed, LabLineReader.samplePrefix.replacing(in: printed, with: "")]
            // "Kreatinin (enzymatisch)" is a name, in "Hämoglobin (g/dl)" the brackets hold the unit.
            if printed.contains("("), !LabUnitText.anyUnit.matches(printed) { forms.append(LabLineReader.brackets.replacing(in: printed, with: " ")) }
            for form in forms {
                if let id = library.id(forKey: LabText.key(form)) {
                    return (id, printed, words[count...].joined(separator: " "))
                }
            }
        }
        return nil
    }

    private static let valueToken = Pattern("^(?:[<>~]=?)?" + LabNumbers.pattern + #"(?:[+*!HL-]{0,3}|(?:\s*[-/].*)?|%)$"#)

    /// The words before the first number, unit or result in words, and what follows.
    private static func unknownName(_ line: String) -> (printed: String, rest: String) {
        let words = LabText.words(line)
        let end = words.indices.dropFirst().first { index in
            let word = words[index]
            return valueToken.matches(word) || word.first == "<" || word.first == ">" || mark(word) != nil || textResult.matches(word)
                || LabUnitText.anyUnit.first(in: word)?.groups[0] == word
        } ?? words.count
        return (words[..<end].joined(separator: " "), words[end...].joined(separator: " "))
    }

    /// Only albumin and creatinine have a urine marker. Leukocytes in urine must never become a blood count.
    private func moveToUrine(_ facts: inout Facts) {
        guard let id = facts.markerId, library[id]?.specimen != .urine else { return }
        facts.markerId = ["creatinine": "urine_creatinine", "albumin": "urine_albumin"][id]
        if facts.markerId == nil { facts.issues.append(.urineAnalyteNotSupported) }
    }

    // MARK: Range

    struct RangeReading {
        var low: Double?
        var high: Double?
        var lowInclusive = true
        var highInclusive = true
        /// nil = no range found.
        var text: String?
        /// The line without the range.
        var rest: String
        /// Where the range stood in `rest`.
        var position: String.Index
        var isSexed = false
        var needsSex = false
    }

    func readRange(_ text: String) -> RangeReading {
        var result = RangeReading(rest: text, position: text.startIndex)
        func number(_ group: String?) -> Double? { group.flatMap { LabNumbers.read($0, decimal)?.value } }
        func cut(_ match: Pattern.Match) {
            result.text = match.groups[0]?.trimmingCharacters(in: .whitespaces)
            let before = String(text[..<match.range.lowerBound])
            result.rest = before + " " + text[match.range.upperBound...]
            result.position = result.rest.index(result.rest.startIndex, offsetBy: before.count)
        }

        let sexed = LabLineReader.sexedRange.all(in: text)
        if sexed.count >= 2 {
            result.isSexed = true
            result.text = sexed.compactMap { $0.groups[0]?.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            guard let sex else { result.needsSex = true; return result }
            let words = sex == .male ? ["m", "♂", "männer", "men", "male", "männl", "männl."] : ["w", "f", "♀", "frauen", "women", "female", "weibl", "weibl."]
            if let body = sexed.first(where: { words.contains(($0.groups[1] ?? "").lowercased()) })?.groups[2] {
                let own = readRange(body)
                (result.low, result.high, result.lowInclusive, result.highInclusive) = (own.low, own.high, own.lowInclusive, own.highInclusive)
            }
            return result
        }
        if let match = LabLineReader.closedRange.first(in: text) {
            cut(match)
            // Limits that don't rise are a misread, not a range.
            if let low = number(match.groups[1]), let high = number(match.groups[2]), low < high { (result.low, result.high) = (low, high) }
        } else if let match = LabLineReader.upperLimit.first(in: text) {
            cut(match)
            result.high = number(match.groups[2])
            result.highInclusive = !["<", "unter", "below"].contains((match.groups[1] ?? "").lowercased())
        } else if let match = LabLineReader.lowerLimit.first(in: text) {
            cut(match)
            result.low = number(match.groups[2])
            result.lowInclusive = ![">", "über", "above"].contains((match.groups[1] ?? "").lowercased())
        }
        return result
    }

    // MARK: Checks, the same for every source

    private struct Facts {
        var raw: String
        var printedName: String
        var markerId: String?
        var value: String?
        var sign: String?
        var mark: LabMark?
        var unit: String?
        /// Every number with the unit behind it.
        var pairs: [(number: String, unit: String)] = []
        var text: String?
        var range: RangeReading?
        var rangeText = ""
        var note: String?
        /// A letter stands inside the number.
        var isMisread = false
        var issues: [LabIssue] = []

        /// Half a limit is worse than none. The printed text stays for the review screen.
        mutating func dropLimits() {
            range?.low = nil
            range?.high = nil
            issues.removeAll { $0 == .earlierValuesIgnored }
            if !issues.contains(.severalNumbers) { issues.append(.brokenNumber) }
        }

        mutating func take(_ range: RangeReading) {
            self.range = range
            rangeText = range.text ?? ""
        }
    }

    private func finish(_ facts: Facts, looksLikeResult: Bool, isConfirmed: Bool = false) -> LabReading {
        var issues = facts.issues
        let sign = facts.sign.map { String($0.prefix(1)) }
        var result = LabResult(id: makeID(), markerId: facts.markerId, printedName: facts.printedName.trimmingCharacters(in: CharacterSet(charactersIn: " :.")),
                               printedValue: (sign ?? "") + (facts.value ?? ""), unit: facts.unit, labMark: facts.mark, note: facts.note)
        if let range = facts.range {
            (result.low, result.high, result.lowInclusive, result.highInclusive) = (range.low, range.high, range.lowInclusive, range.highInclusive)
        }
        if let text = facts.text, facts.value == nil {
            result.textResult = text
            result.printedValue = text
        } else if let printed = facts.value {
            if !facts.isMisread, let number = LabNumbers.read(printed, decimal) {
                result.value = number.value
                result.qualifier = sign.flatMap(LabQualifier.init)
                if number.isAmbiguous { issues.append(.ambiguousSeparator) }
            } else {
                issues.append(.unreadableNumber)
                issues.removeAll { $0 == .brokenNumber }
            }
        }
        checkUnit(&result, &issues, rangeText: facts.rangeText)
        if let value = result.value, result.qualifier == nil, result.hasPrintedRange, let mark = result.labMark, mark != .unclear {
            let own = LabStatusEngine.compare(value, nil, low: result.low, high: result.high,
                                              lowInclusive: result.lowInclusive, highInclusive: result.highInclusive)
            if own != (mark == .high ? .high : .low) { issues.append(.flagDisagrees) }
        }
        if LabLineReader.hemolysis.matches(facts.raw) { issues.append(.hemolysis) }
        if isConfirmed { issues.removeAll { [.severalNumbers, .valueOrLimit, .brokenNumber, .wordsBeforeValue, .unreadRemainder, .ambiguousSeparator, .joinedLines].contains($0) } }
        result.issues = issues
        let confidence = result.textResult != nil && facts.markerId != nil ? 0.6
            : result.value == nil ? 0 : max(0, 1 - issues.map(\.cost).reduce(0, +))
        return LabReading(result: result, confidence: (confidence * 100).rounded() / 100,
                          cells: LabCells(name: result.printedName, value: result.printedValue, unit: facts.unit ?? "", range: facts.rangeText),
                          looksLikeResult: looksLikeResult)
    }

    private func checkUnit(_ result: inout LabResult, _ issues: inout [LabIssue], rangeText: String) {
        guard let value = result.value, let id = result.markerId, let marker = library[id] else { return }
        if result.unit == nil {
            if marker.units[0].unit == "ratio" {
                result.unit = "ratio"
            } else if let unit = fittingUnit(marker, low: result.low, high: result.high) {
                result.unit = unit.unit
                issues.append(.unitInferred)
            } else {
                issues.append(.unitMissing)
                return
            }
        }
        guard let printed = result.unit, let hit = library.unit(printed, of: id), let owner = library[hit.markerId] else {
            issues.append(.unknownUnit)
            return
        }
        let canonical = hit.unit.toCanonical(value)
        guard canonical.isFinite else { return }
        result.markerId = hit.markerId
        result.canonical = canonical
        if result.qualifier == nil, !owner.plausible.contains(canonical) { issues.append(.implausible) }
        if hit.markerId == "d_dimer", !hit.unit.unit.hasSuffix("FEU"), !hit.unit.unit.hasSuffix("DDU") { issues.append(.feuOrDdu) }
        if ["urea", "bun"].contains(hit.markerId), LabUnitText.key(printed) == "mg/dl", let high = result.high {
            // Urea up to about 43–50 mg/dL, urea nitrogen up to about 20–25 mg/dL. The same sample differs by 2.14.
            if hit.markerId == "urea" ? high <= 26 : high > 30 { issues.append(.ureaOrBun) }
        } else if result.hasPrintedRange, !issues.contains(.unitInferred), !fits(owner, hit.unit, low: result.low, high: result.high),
                  fittingUnit(owner, low: result.low, high: result.high) != nil {
            issues.append(.unitDoubtful)
        }
        if !issues.contains(.brokenNumber), hasLostDecimalSign(result, value, owner, hit.unit, rangeText) { issues.append(.brokenNumber) }
    }

    /// "1057 mg/dl 70,3-99,1" and "6,5-85": one number is printed without decimals, and ten times less would fit.
    private func hasLostDecimalSign(_ result: LabResult, _ value: Double, _ marker: Biomarker, _ unit: LabUnit, _ rangeText: String) -> Bool {
        let limits = LabNumbers.any.all(in: rangeText).compactMap { $0.groups[0] }
        func digits(_ text: String) -> Int? { LabLineReader.decimals.first(in: text)?.groups[1]?.count }
        guard result.low != nil || result.high != nil, let most = (limits + [result.printedValue]).compactMap(digits).max() else { return false }
        let shift = pow(10, Double(most))
        if digits(result.printedValue) == nil, limits.allSatisfy({ digits($0) != nil }), let high = result.high ?? result.low.map({ $0 * 2 }), value > high { return true }
        guard limits.contains(where: { digits($0) == nil }), !fits(marker, unit, low: result.low, high: result.high) else { return false }
        func shifted(_ limit: Double?) -> Double? { limit.map { $0 == $0.rounded() ? $0 / shift : $0 } }
        return fits(marker, unit, low: result.low, high: shifted(result.high)) || fits(marker, unit, low: shifted(result.low), high: result.high)
    }

    /// The one unit whose fallback range agrees with the printed limits. nil when none or several do.
    private func fittingUnit(_ marker: Biomarker, low: Double?, high: Double?) -> LabUnit? {
        var found: LabUnit?
        for unit in marker.units where fits(marker, unit, low: low, high: high) {
            if let found, found.factor != unit.factor || found.offset != unit.offset { return nil }
            found = found ?? unit
        }
        return found
    }

    /// Ranges of different laboratories stay within this factor of each other, units are further apart. A design choice.
    private static let rangeAgreement = log(1.6)

    private func fits(_ marker: Biomarker, _ unit: LabUnit, low: Double?, high: Double?) -> Bool {
        marker.ranges.contains { range in
            var compared = false
            for (printed, own) in [(low, range.low), (high, range.high)] {
                guard let printed, let own, printed > 0, own > 0 else { continue }
                let canonical = unit.toCanonical(printed)
                guard canonical > 0, abs(log(canonical / own)) <= LabLineReader.rangeAgreement else { return false }
                compared = true
            }
            return compared
        }
    }
}
