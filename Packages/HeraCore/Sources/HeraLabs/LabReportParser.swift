import Foundation
import HeraBase

/// Turns recognised text into a draft the person confirms. Runs on the device; the text never leaves it.
public struct LabReportParser: Sendable {
    public let library: LabLibrary
    public let person: LabPerson
    public let today: DayKey
    private let makeID: @Sendable () -> UUID

    /// `library`: with the person's own names, see `LabLibrary.adding(personalNames:)`. `makeID` is only for tests.
    public init(library: LabLibrary = .shared, person: LabPerson, today: DayKey, makeID: @escaping @Sendable () -> UUID = { UUID() }) {
        self.library = library
        self.person = person
        self.today = today
        self.makeID = makeID
    }

    /// From plain text lines in reading order. `existing` are the stored reports, to find values that are already there.
    public func draft(lines: [String], existing: [LabReport] = [], fileHash: String? = nil) -> LabDraft {
        build(lines.map { Line(text: $0) }, sampleDay: nil, existing: existing, fileHash: fileHash)
    }

    /// From recognised pieces with their places. Finds the columns, so it is safer than plain lines.
    /// `sampleDay`: which sample to read when the table lists several (`LabDraft.otherDays`); nil = the newest.
    public func draft(fragments: [LabFragment], sampleDay: DayKey? = nil, existing: [LabReport] = [], fileHash: String? = nil) -> LabDraft {
        let page = LabRows.build(fragments)
        var draft = build(page.rows.map { Line(text: $0.text, row: $0) }, sampleDay: sampleDay, existing: existing, fileHash: fileHash)
        if page.isTilted { draft.issues.append(.tiltedPhoto) }
        return draft
    }

    /// One line for a value typed by hand or read out by the buddy: "Ferritin 85 ng/ml".
    public func row(_ line: String) -> LabDraftRow {
        let decimal = LabNumbers.decimalSign(in: [LabText.clean(line)], fallback: fallbackSign)
        return row(reader(decimal).read(line), text: line)
    }

    /// A row after the person changed its parts or chose a marker. `markerId` nil = keep it as printed, without a marker.
    /// Then call `LabDraft.match(with:)` again.
    public func edited(_ row: LabDraftRow, cells: LabCells, markerId: String?, decimalSign: LabDecimalSign) -> LabDraftRow {
        var reading = reader(decimalSign).read(cells, raw: row.sourceText, markerId: markerId, isConfirmed: true)
        reading.result.id = row.id
        reading.result.section = row.result.section
        reading.result.note = row.result.note
        var new = row
        new.result = reading.result
        new.cells = cells
        new.confidence = reading.confidence
        new.isConfirmed = new.canBeIncluded
        new.isIncluded = new.canBeIncluded
        return new
    }

    // MARK: Lines

    private struct Line {
        var text: String
        var row: LabRow?
    }

    private static let urineHeading = Pattern(
        #"^\W*(?:sammel|spontan|morgen|mittelstrahl|\d+\s*h)?[-\s]*(?:urine?|harn)[-\s]*"#
        + #"(?:status|analyse|untersuchung|diagnostik|chemie|analysis|chemistry|sediment)?\s*:?\s*$"#, ignoringCase: true)
    private static let bloodHeading = Pattern(
        #"\b(?:blutbild|differentialblutbild|hämatologie|haematologie|hematology|serum|plasma|klinische chemie|chemistry|gerinnung|coagulation|"#
        + #"hormone|schilddrüse|thyroid|lipide|lipids|fettstoffwechsel|leber|niere|elektrolyte|electrolytes|vitamine|vitamins|immunologie|proteine|"#
        + #"eisenstoffwechsel|blood count|liver|kidney)\b"#, ignoringCase: true)
    private static let spacedNumber = Pattern(#"\s\d"#)
    private static let digit = Pattern(#"\d"#)
    private static let startsWithValue = Pattern("^(?:[<>~]=?\\s*)?" + LabNumbers.pattern + #"(?:[\s+*!]|$)"#)
    private static let personal = Pattern(
        #"geb\w*[.:]|geboren|birth|\bdob\b|patient|name\s*:|adresse|address|stra(?:ß|ss)e|gasse\b|sv-?\s?n(?:r|umme)|versicherung|insurance|"#
        + #"\btel\b|telefon|phone|\bfax\b|e-?mail|@|\bdr\.|\bherrn?\b|\bfrau\b|\bmr\.?\b|\bmrs\.?\b|einsender|zuweis|fallnummer|auftrag|order|iban"#,
        ignoringCase: true)

    private var fallbackSign: LabDecimalSign { HeraLanguage.isGerman ? .comma : .point }

    private func reader(_ decimal: LabDecimalSign) -> LabLineReader {
        LabLineReader(library: library, sex: person.sex, decimal: decimal, makeID: makeID)
    }

    private func build(_ lines: [Line], sampleDay: DayKey?, existing: [LabReport], fileHash: String?) -> LabDraft {
        let texts = lines.map { LabText.clean($0.text) }
        let decimal = LabNumbers.decimalSign(in: texts, fallback: fallbackSign)
        let reader = reader(decimal)
        var draft = LabDraft(id: makeID(), decimalSign: decimal, sourceFileHash: fileHash)
        var results = Set<Int>()
        var columns: LabColumns?
        var tableDays: [DayKey] = []
        var urine = false
        var section: String?
        var index = 0
        while index < lines.count {
            defer { index += 1 }
            let text = texts[index]
            guard !text.isEmpty else { continue }
            if let row = lines[index].row, let heading = LabColumns(row) {
                columns = heading
                if tableDays.isEmpty { tableDays = heading.days }
                results.insert(index)
                continue
            }
            if let isUrine = LabReportParser.heading(text) {
                urine = isUrine
                section = text.trimmingCharacters(in: CharacterSet(charactersIn: " :"))
                continue
            }
            let day = sampleDay ?? tableDays.first
            let next = index + 1 < lines.count ? index + 1 : nil
            var reading = read(lines[index], columns, day, reader, urine)
            var source = lines[index].text
            if let next, let joined = join(index, next, lines, texts, reading, columns, day, reader, urine) {
                reading = joined
                source += " " + lines[next].text
                results.insert(next)
                index = next
            }
            guard reading.looksLikeResult, reading.result.markerId != nil || !LabReportParser.personal.matches(text) else {
                draft.leftOutLines += 1
                continue
            }
            reading.result.section = section
            results.insert(index)
            var row = row(reading, text: source)
            row.box = lines[index].row?.box
            draft.rows.append(row)
        }
        markRepeated(&draft.rows)
        readHeader(LabHeader(texts) { results.contains($0) }, tableDays: tableDays, sampleDay: sampleDay, into: &draft)
        if draft.rows.isEmpty { draft.issues.append(.nothingFound) }
        draft.match(with: existing)
        return draft
    }

    private func read(_ line: Line, _ columns: LabColumns?, _ day: DayKey?, _ reader: LabLineReader, _ urine: Bool) -> LabReading {
        guard let row = line.row, let cells = columns?.cells(of: row, day: day) else { return reader.read(line.text, urine: urine) }
        let reading = reader.read(cells, raw: line.text, urine: urine)
        // The columns don't fit this line (a new table without a heading, text under the table): read it as text.
        guard reading.result.value == nil, reading.result.textResult == nil, cells.range.isEmpty else { return reading }
        return reader.read(line.text, urine: urine)
    }

    /// "LDL-" / "Cholesterin 128 mg/dl": a name broken over two lines, or a name with its value below. nil when the lines are independent.
    private func join(_ index: Int, _ next: Int, _ lines: [Line], _ texts: [String], _ reading: LabReading, _ columns: LabColumns?, _ day: DayKey?,
                      _ reader: LabLineReader, _ urine: Bool) -> LabReading? {
        let first = texts[index], second = texts[next]
        guard LabReportParser.heading(second) == nil else { return nil }
        if isOnlyName(first) {
            let words = LabText.words(first).count
            let joinedName = reader.matchName(first + " " + second)
            let spansBoth = joinedName.map { LabText.words($0.printed).count > words } ?? false
            // Names in one column and values in another one below: which value belongs to which name can't be told.
            let isColumnOfNames = index > 0 && isOnlyName(texts[index - 1]) && reader.matchName(texts[index - 1]) != nil
            let isColumnOfValues = next + 1 < texts.count && LabReportParser.startsWithValue.matches(texts[next + 1])
            let hasValueBelow = reading.result.markerId != nil && LabReportParser.startsWithValue.matches(second) && !isColumnOfNames && !isColumnOfValues
            guard spansBoth || hasValueBelow else { return nil }
            var joined: LabReading
            if let columns, let row = lines[next].row, var cells = columns.cells(of: row, day: day) ?? columns.valueCells(of: row, day: day) {
                cells.name = first + " " + cells.name
                joined = reader.read(cells, raw: first + " " + second, urine: urine)
            } else {
                joined = reader.read(first + " " + second, urine: urine)
            }
            let alone = reader.matchName(second)?.id
            if hasValueBelow || !first.hasSuffix("-") && alone != nil && alone != joinedName?.id { joined.add(.joinedLines) }
            return joined.result.value == nil && joined.result.textResult == nil ? nil : joined
        }
        // "Alkalische 64 U/l 40-129" / "Phosphatase": the value stands beside the first half of the name.
        if reading.result.markerId == nil, reading.result.value != nil, isOnlyName(second), reader.matchName(second) == nil,
           let id = library.id(forKey: LabText.key(reading.result.printedName + second)) {
            var cells = reading.cells
            cells.name += " " + second
            return reader.read(cells, raw: first + " " + second, markerId: id, urine: urine)
        }
        return nil
    }

    private func isOnlyName(_ text: String) -> Bool {
        !text.isEmpty && !LabReportParser.digit.matches(text) && LabText.words(text).count <= 5 && !LabLineReader.textResult.matches(text)
            && LabReportParser.heading(text) == nil && !LabReportParser.personal.matches(text)
    }

    /// true = urine from here on, false = blood, nil = no heading.
    private static func heading(_ text: String) -> Bool? {
        guard !digit.matches(text) || LabText.words(text).count <= 4 && !spacedNumber.matches(text), !LabLineReader.textResult.matches(text) else { return nil }
        if urineHeading.matches(text) { return true }
        return bloodHeading.matches(text) ? false : nil
    }

    // MARK: Rows

    private func row(_ reading: LabReading, text: String) -> LabDraftRow {
        var row = LabDraftRow(result: reading.result, confidence: reading.confidence, isIncluded: false, cells: reading.cells, sourceText: text,
                              suggestions: reading.result.issues.contains(.unknownMarker) ? library.suggestions(for: reading.result.printedName).map(\.id) : [])
        row.isIncluded = row.review == .ready
        return row
    }

    /// "HbA1c 5,3 %" and "HbA1c 34 mmol/mol" are one test. The first one that could be read stays ticked.
    private func markRepeated(_ rows: inout [LabDraftRow]) {
        var seen = Set<String>()
        for index in rows.indices {
            guard let id = rows[index].result.markerId, rows[index].result.value != nil, rows[index].confidence >= 0.5 else { continue }
            guard !seen.insert(id).inserted else { continue }
            rows[index].result.issues.append(.repeated)
            rows[index].confidence = max(0, rows[index].confidence - LabIssue.repeated.cost)
            rows[index].isIncluded = false
        }
    }

    // MARK: Header

    private func readHeader(_ header: LabHeader, tableDays: [DayKey], sampleDay: DayKey?, into draft: inout LabDraft) {
        draft.lab = header.lab
        draft.fasting = header.fasting
        let dates = header.dates.filter { $0.day != person.birthDay }
        draft.dayCandidates = Array(Set(dates.flatMap { [$0.day] + ($0.other.map { [$0] } ?? []) } + tableDays).filter { $0 <= today }).sorted(by: >)
        if let day = sampleDay ?? tableDays.first {
            draft.otherDays = tableDays.filter { $0 != day }
            if sampleDay == nil, tableDays.count > 1 { draft.issues.append(.severalDates) }
            draft.time = dates.first { $0.day == day }?.time
            setDay(day, &draft)
            return
        }
        guard let label = dates.map(\.label).min(), label != .none else {
            draft.issues.append(.dateMissing)
            return
        }
        let best = dates.filter { $0.label == label }
        guard let newest = best.max(by: { $0.day < $1.day }) else { return }
        if Set(best.map(\.day)).count > 1 { draft.issues.append(.severalDates) }
        if label != .collected { draft.issues.append(.dateOfReport) }
        draft.time = label == .collected ? newest.time : nil
        guard let other = newest.other, other <= today else { return setDay(newest.day, &draft) }
        if newest.day > today { return setDay(other, &draft) }
        // "03/04/2031": Austrian and German reports write the day first, others can't be told apart.
        draft.issues.append(.dateAmbiguous)
        if draft.decimalSign == .comma { draft.day = newest.day }
    }

    private func setDay(_ day: DayKey, _ draft: inout LabDraft) {
        if day > today { draft.issues.append(.dateInFuture) } else { draft.day = day }
    }

    // MARK: Rows from a table file or from an online helper

    /// A draft from cells that are already sorted, with the same checks as a scanned line.
    func draft(day: DayKey?, time: ClockTime?, lab: String?, fasting: Bool?, rows: [(cells: LabCells, raw: String, section: String?, note: String?)],
               decimalSign: LabDecimalSign) -> LabDraft {
        let reader = reader(decimalSign)
        var draft = LabDraft(id: makeID(), time: time, lab: lab, fasting: fasting, decimalSign: decimalSign)
        if let day { setDay(day, &draft) } else { draft.issues.append(.dateMissing) }
        draft.rows = rows.map { source in
            var reading = reader.read(source.cells, raw: source.raw)
            reading.result.section = source.section
            reading.result.note = source.note
            return row(reading, text: source.raw)
        }
        markRepeated(&draft.rows)
        return draft
    }

    /// The lines an online helper may see if the person agrees: results and table headings only. Name, birth date, address, numbers of
    /// patient and insurance, and everything above the first result stay here. Show the text before sending it.
    public func linesForHelper(_ lines: [String]) -> [String] {
        let texts = lines.map(LabText.clean)
        let reader = reader(LabNumbers.decimalSign(in: texts, fallback: fallbackSign))
        guard let first = texts.firstIndex(where: { reader.read($0).looksLikeResult && !LabReportParser.personal.matches($0) }) else { return [] }
        return texts[first...].filter { text in
            !LabReportParser.personal.matches(text) && LabHeader.dates(in: text).isEmpty
                && (LabReportParser.heading(text) != nil || LabUnitText.anyUnit.matches(text) || reader.read(text).looksLikeResult)
        }
    }

    /// The helper's answer, checked like any other line. `lines` are the ones that were sent. A value that doesn't stand in its line is
    /// marked and can't start ticked. Day, laboratory and fasting state come from the local reading of the report.
    public func draft(_ answer: LabHelperAnswer, lines: [String], header: LabDraft) -> LabDraft {
        let decimal = LabNumbers.decimalSign(in: lines.map(LabText.clean), fallback: header.decimalSign)
        let sources = answer.results.map { lines.indices.contains($0.sourceLine) ? lines[$0.sourceLine] : "" }
        var draft = draft(day: header.day, time: header.time, lab: header.lab, fasting: header.fasting, rows: zip(answer.results, sources).map { result, line in
            (LabCells(name: result.nameAsPrinted, value: result.valueText + (result.flaggedByLab ? " *" : ""), unit: result.unitAsPrinted ?? "",
                      range: LabCells.range(low: result.rangeLow, high: result.rangeHigh, decimal)), line, nil, nil)
        }, decimalSign: decimal)
        draft.issues = header.issues.filter { $0 != .nothingFound } + (draft.rows.isEmpty ? [.nothingFound] : [])
        draft.dayCandidates = header.dayCandidates
        draft.otherDays = header.otherDays
        draft.sourceFileHash = header.sourceFileHash
        for (index, source) in sources.enumerated() {
            func compact(_ text: String) -> String { LabText.clean(text).filter { !$0.isWhitespace } }
            let value = compact(answer.results[index].valueText)
            let limits = [answer.results[index].rangeLow, answer.results[index].rangeHigh].compactMap { $0 }
            let printed = LabNumbers.any.all(in: source).compactMap { $0.groups[0].flatMap { LabNumbers.read($0, decimal)?.value } }
            guard value.isEmpty || !compact(source).contains(value) || !limits.allSatisfy(printed.contains) else { continue }
            draft.rows[index].result.issues.append(.notInSource)
            draft.rows[index].confidence = 0
            draft.rows[index].isIncluded = false
        }
        return draft
    }
}

extension LabReading {
    mutating func add(_ issue: LabIssue) {
        result.issues.append(issue)
        confidence = max(0, ((confidence - issue.cost) * 100).rounded() / 100)
    }
}

extension LabColumns {
    /// Cells of a line without a name, under a name that stood alone.
    func valueCells(of row: LabRow, day: DayKey?) -> LabCells? {
        guard let first = row.cells.first else { return nil }
        var padded = row
        padded.cells.insert(LabFragment("-", page: row.page, x: columns.first?.left ?? 0, y: first.y, width: 0.000_1, height: first.height), at: 0)
        guard var cells = cells(of: padded, day: day) else { return nil }
        cells.name = ""
        return cells
    }
}

extension LabCells {
    /// "3.5 - 5.1", "<= 5", ">= 60" with the decimal sign of the document.
    static func range(low: Double?, high: Double?, _ decimal: LabDecimalSign) -> String {
        func number(_ value: Double) -> String { LabCSV.plain(value).replacingOccurrences(of: ".", with: decimal.rawValue) }
        return switch (low, high) {
        case (let low?, let high?): number(low) + " - " + number(high)
        case (nil, let high?): "<= " + number(high)
        case (let low?, nil): ">= " + number(low)
        case (nil, nil): ""
        }
    }
}

/// What an online helper returns for lines Hera couldn't read itself. It only copies; markers, units and verdicts stay Hera's job.
public struct LabHelperAnswer: Codable, Equatable, Sendable {
    public struct Result: Codable, Equatable, Sendable {
        /// Index into the lines that were sent.
        public var sourceLine: Int
        public var nameAsPrinted: String
        public var valueText: String
        public var unitAsPrinted: String?
        public var rangeLow: Double?
        public var rangeHigh: Double?
        public var flaggedByLab: Bool

        public init(sourceLine: Int, nameAsPrinted: String, valueText: String, unitAsPrinted: String?, rangeLow: Double?, rangeHigh: Double?,
                    flaggedByLab: Bool) {
            self.sourceLine = sourceLine
            self.nameAsPrinted = nameAsPrinted
            self.valueText = valueText
            self.unitAsPrinted = unitAsPrinted
            self.rangeLow = rangeLow
            self.rangeHigh = rangeHigh
            self.flaggedByLab = flaggedByLab
        }

        enum CodingKeys: String, CodingKey {
            case sourceLine = "source_line", nameAsPrinted = "name_as_printed", valueText = "value_text", unitAsPrinted = "unit_as_printed",
                 rangeLow = "range_low", rangeHigh = "range_high", flaggedByLab = "flagged_by_lab"
        }
    }

    /// Not used for the report's day: Hera reads that itself.
    public var collectedOn: String?
    public var results: [Result]

    public init(collectedOn: String? = nil, results: [Result]) {
        self.collectedOn = collectedOn
        self.results = results
    }

    enum CodingKeys: String, CodingKey { case collectedOn = "collected_on", results }
}
