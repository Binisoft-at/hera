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
    /// `sampleDay`: which sample to read when the report shows several (`LabDraft.otherDays`); nil = the newest.
    public func draft(lines: [String], sampleDay: DayKey? = nil, existing: [LabReport] = [], fileHash: String? = nil) -> LabDraft {
        build(lines.map { Line(text: $0) }, sampleDay: sampleDay, existing: existing, fileHash: fileHash)
    }

    /// From recognised pieces with their places. Finds the columns, so it is safer than plain lines.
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
    private static let stoolHeading = Pattern(#"^\W*(?:stuhl|stool)[-\s]*(?:status|analyse|untersuchung|diagnostik|probe|test|analysis)?\s*:?\s*$"#, ignoringCase: true)
    private static let salivaHeading = Pattern(#"^\W*(?:speichel|saliva)[-\s]*(?:analyse|untersuchung|diagnostik|probe|profil|test|analysis)?\s*:?\s*$"#, ignoringCase: true)
    /// "Mineralstoffe im Vollblut", "Vollblut:".
    private static let wholeBloodHeading = Pattern(#"^\W*(?:[\p{L}-]+\s+(?:und\s+[\p{L}-]+\s+)?(?:im|aus|in)\s+)?(?:EDTA-?\s?)?(?:vollblut|whole blood)(?:[-\s]*(?:analyse|untersuchung|analysis))?\s*:?\s*$"#, ignoringCase: true)
    private static let bloodHeading = Pattern(
        #"\b(?:blutbild|differentialblutbild|hämatologie|haematologie|hematology|serum|plasma|klinische chemie|chemistry|gerinnung|coagulation|"#
        + #"hormone|schilddrüse|thyroid|lipide|lipids|fettstoffwechsel|leber|niere|elektrolyte|electrolytes|vitamine|vitamins|immunologie|proteine|"#
        + #"eisenstoffwechsel|blood count|liver|kidney)\b"#, ignoringCase: true)
    private static let spacedNumber = Pattern(#"\s\d"#)
    private static let digit = Pattern(#"\d"#)
    private static let startsWithValue = Pattern("^(?:[<>~]=?\\s*)?" + LabNumbers.pattern + #"(?:[\s+*!]|$)"#)
    private static let personal = Pattern(
        #"\bgeb\w*[.:]|\bgeboren|birth|\bdob\b|patient|name\s*:|adresse|address|stra(?:ß|ss)e|gasse\b|sv-?\s?n(?:r|umme)|versicherung|insurance|"#
        + #"\btel\b|telefon|phone|\bfax\b|e-?mail|@|\bdr\.|\bherrn?\b|\bfrau\b|\bmr\.?\b|\bmrs\.?\b|einsender|zuweis|fallnummer|auftrag|\border|iban"#,
        ignoringCase: true)

    static func isPersonal(_ text: String) -> Bool { personal.matches(text) }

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
        var places: [Place] = []
        var columns: LabColumns?
        // Known before the first line is read: the next page can have a table with a newer day.
        let headings = lines.indices.map { index in
            lines[index].row.flatMap { LabColumns($0, isBelowLabels: index > 0 && LabHeader.hasLabel(texts[index - 1])) }
        }
        let tableDays = Array(Set(headings.compactMap { $0?.days }.joined())).sorted(by: >)
        let day = sampleDay ?? tableDays.first
        var place = LabPlace.blood
        var section: String?
        var index = 0
        while index < lines.count {
            defer { index += 1 }
            let text = texts[index]
            guard !text.isEmpty else { continue }
            if let heading = headings[index] {
                columns = heading
                results.insert(index)
                continue
            }
            if let own = LabReportParser.heading(text) {
                place = own
                section = text.trimmingCharacters(in: CharacterSet(charactersIn: " :"))
                continue
            }
            let next = index + 1 < lines.count ? index + 1 : nil
            var reading = read(lines[index], columns, day, reader, place)
            var source = lines[index].text
            if let next, let joined = join(index, next, lines, texts, reading, columns, day, reader, place) {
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
            // A table of its own for another sample.
            if let days = columns?.days, let day, !days.isEmpty, !days.contains(day) { continue }
            var row = row(reading, text: source)
            row.box = lines[index].row?.box
            draft.rows.append(row)
            places.append(Place(line: index, day: columns?.hasPrevious == true ? nil : ownDay(of: reading, in: text)))
        }
        readHeader(texts, results: results, places: places, tableDays: tableDays, sampleDay: sampleDay, into: &draft)
        markRepeated(&draft.rows)
        if draft.rows.isEmpty { draft.issues.append(.nothingFound) }
        draft.match(with: existing)
        return draft
    }

    private func read(_ line: Line, _ columns: LabColumns?, _ day: DayKey?, _ reader: LabLineReader, _ place: LabPlace) -> LabReading {
        guard let row = line.row, let cells = columns?.cells(of: row, day: day) else { return reader.read(line.text, place: place) }
        let reading = reader.read(cells, raw: line.text, place: place)
        // The columns don't fit this line (a new table without a heading, text under the table): read it as text.
        guard reading.result.value == nil, reading.result.textResult == nil, cells.range.isEmpty else { return reading }
        return reader.read(line.text, place: place)
    }

    /// "LDL-" / "Cholesterin 128 mg/dl": a name broken over two lines, or a name with its value below. nil when the lines are independent.
    private func join(_ index: Int, _ next: Int, _ lines: [Line], _ texts: [String], _ reading: LabReading, _ columns: LabColumns?, _ day: DayKey?,
                      _ reader: LabLineReader, _ place: LabPlace) -> LabReading? {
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
                joined = reader.read(cells, raw: first + " " + second, place: place)
            } else {
                joined = reader.read(first + " " + second, place: place)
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
            return reader.read(cells, raw: first + " " + second, markerId: id, place: place)
        }
        return nil
    }

    private func isOnlyName(_ text: String) -> Bool {
        !text.isEmpty && !LabReportParser.digit.matches(text) && LabText.words(text).count <= 5 && !LabLineReader.textResult.matches(text)
            && LabReportParser.heading(text) == nil && !LabReportParser.personal.matches(text)
    }

    /// What the lines from here on were measured in. nil = no heading.
    static func heading(_ text: String) -> LabPlace? {
        guard !digit.matches(text) || LabText.words(text).count <= 4 && !spacedNumber.matches(text), !LabLineReader.textResult.matches(text) else { return nil }
        if urineHeading.matches(text) { return .urine }
        if stoolHeading.matches(text) { return .stool }
        if salivaHeading.matches(text) { return .saliva }
        if wholeBloodHeading.matches(text) { return .wholeBlood }
        return bloodHeading.matches(text) ? .blood : nil
    }

    // MARK: Rows

    private func row(_ reading: LabReading, text: String) -> LabDraftRow {
        var row = LabDraftRow(result: reading.result, confidence: reading.confidence, isIncluded: false, cells: reading.cells, sourceText: text,
                              suggestions: reading.result.issues.contains(.unknownMarker) ? library.suggestions(for: reading.result.printedName).map(\.id) : [])
        row.isIncluded = row.review == .ready
        return row
    }

    /// "HbA1c 5,3 %" and "HbA1c 34 mmol/mol" are one test. The one that was read best stays ticked, of equal ones the first. When two
    /// good ones say something else, the person chooses.
    private func markRepeated(_ rows: inout [LabDraftRow]) {
        let readable = rows.indices.filter { rows[$0].result.markerId != nil && rows[$0].result.value != nil && rows[$0].confidence >= 0.5 }
        for same in Dictionary(grouping: readable, by: { rows[$0].result.markerId }).values where same.count > 1 {
            let best = same.dropFirst().reduce(same[0]) { rows[$1].confidence > rows[$0].confidence ? $1 : $0 }
            let isDisputed = same.contains { rows[$0].confidence == rows[best].confidence && !LabReportParser.agree(rows[$0].result, rows[best].result) }
            for index in same where isDisputed || index != best {
                rows[index].result.issues.append(.repeated)
                rows[index].confidence = max(0, rows[index].confidence - LabIssue.repeated.cost)
                rows[index].isIncluded = false
            }
        }
    }

    /// The same number, or one that differs only by rounding in another unit.
    private static func agree(_ a: LabResult, _ b: LabResult) -> Bool {
        if LabDraft.isSameValue(a, b) { return true }
        guard a.qualifier == b.qualifier, LabUnitText.key(a.unit ?? "") != LabUnitText.key(b.unit ?? ""), let x = a.canonical, let y = b.canonical else { return false }
        return abs(x - y) <= LabLineReader.roundingInOtherUnit * abs(x)
    }

    // MARK: Header

    /// Where a row stood, and the date in its line.
    private struct Place {
        var line: Int
        var day: DayKey?
    }

    /// The date of the only result in a line. Beside earlier results it is probably theirs.
    private func ownDay(of reading: LabReading, in text: String) -> DayKey? {
        let days = LabHeader.dates(in: text).map(\.day)
        guard days.count == 1, !reading.result.issues.contains(where: { [.earlierValuesIgnored, .severalNumbers].contains($0) }) else { return nil }
        return days[0]
    }

    private func readHeader(_ texts: [String], results: Set<Int>, places: [Place], tableDays: [DayKey], sampleDay: DayKey?, into draft: inout LabDraft) {
        var places = places
        defer {
            // A list with the newest result of every test has a date in each line.
            for (index, place) in places.enumerated() {
                guard let own = place.day, own != draft.day, draft.day != nil || places.contains(where: { $0.day != own }) else { continue }
                draft.rows[index].result.issues.append(.otherDay)
                draft.rows[index].confidence = max(0, draft.rows[index].confidence - LabIssue.otherDay.cost)
                draft.rows[index].isIncluded = false
            }
        }
        let header = LabHeader(texts) { results.contains($0) }
        draft.lab = header.lab
        draft.fasting = header.fasting
        let dates = header.dates.filter { $0.day != person.birthDay }
        draft.dayCandidates = Array(Set(dates.flatMap { [$0.day] + ($0.other.map { [$0] } ?? []) } + tableDays + places.compactMap(\.day)).filter { $0 <= today }).sorted(by: >)
        if !tableDays.isEmpty, let day = sampleDay ?? tableDays.first {
            draft.otherDays = tableDays.filter { $0 != day }
            if sampleDay == nil, tableDays.count > 1 { draft.issues.append(.severalDates) }
            // What the top of the report says belongs to the newest sample.
            if day != tableDays.first { draft.fasting = nil }
            draft.time = dates.first { $0.day == day }?.time
            setDay(day, &draft)
            return
        }
        let label = dates.map(\.label).min() ?? .none
        let best = dates.filter { $0.label == label }
        var isDoubtful = Set(best.map(\.day)).count > 1
        let parts = LabSamples(best, rows: Array(zip(places.map(\.line), draft.rows.map(\.result.markerId)))).parts
        // A bare date says nothing, except above the same tests again and again.
        guard label != .none || parts.count > 1, var newest = best.max(by: { $0.day < $1.day }) else {
            draft.issues.append(.dateMissing)
            return
        }
        if let part = parts.first(where: { $0.date.day == sampleDay }) ?? parts.first {
            newest = part.date
            isDoubtful = part.hasSeveralDates || parts.count > 1
            if parts.count > 1 {
                draft.rows = zip(places, draft.rows).filter { part.rows.contains($0.0.line) }.map(\.1)
                places = places.filter { part.rows.contains($0.line) }
                draft.otherDays = parts.map(\.date.day).filter { $0 != part.date.day }
                let own = LabHeader(Array(texts[part.lines])) { results.contains($0 + part.lines.lowerBound) }
                draft.lab = own.lab ?? header.lab
                draft.fasting = own.fasting
            }
        }
        if isDoubtful, sampleDay == nil { draft.issues.append(.severalDates) }
        if label != .collected { draft.issues.append(.dateOfReport) }
        draft.time = label == .collected ? newest.time : nil
        guard let other = newest.other, other <= today else { return setDay(newest.day, &draft) }
        if newest.day > today { return setDay(other, &draft) }
        // "03/04/2031": Austrian and German reports write the day first, American ones the month, others can't be told apart.
        draft.issues.append(.dateAmbiguous)
        if draft.decimalSign == .comma { draft.day = newest.day } else if HeraRegion.current == "US" { draft.day = other }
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
    /// patient and insurance, and everything above the first result stay here. Show the text before sending it. `sampleDay` as in
    /// `draft(lines:)`: the answer gets the day of that sample, so rows of the others stay here too.
    public func linesForHelper(_ lines: [String], sampleDay: DayKey? = nil) -> [String] {
        let texts = lines.map(LabText.clean)
        let reader = reader(LabNumbers.decimalSign(in: texts, fallback: fallbackSign))
        let rows = texts.indices.compactMap { index -> (line: Int, markerId: String?)? in
            let reading = reader.read(texts[index])
            return reading.looksLikeResult && !LabReportParser.personal.matches(texts[index]) ? (index, reading.result.markerId) : nil
        }
        guard let first = rows.first?.line else { return [] }
        let results = Set(rows.map(\.line))
        let dates = LabHeader(texts) { results.contains($0) }.dates.filter { $0.day != person.birthDay }
        let parts = LabSamples(dates.filter { $0.label == dates.map(\.label).min() }, rows: rows).parts
        let own = Set((parts.first { $0.date.day == sampleDay } ?? parts.first)?.rows ?? rows.map(\.line))
        return texts.indices[first...].filter { index in
            !LabReportParser.personal.matches(texts[index]) && LabHeader.dates(in: texts[index]).isEmpty && (!results.contains(index) || own.contains(index))
                && (LabReportParser.heading(texts[index]) != nil || LabUnitText.anyUnit.matches(texts[index]) || results.contains(index))
        }.map { texts[$0] }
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
