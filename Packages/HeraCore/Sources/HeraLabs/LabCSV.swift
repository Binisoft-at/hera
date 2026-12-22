import BinisoftKitCore
import Foundation
import HeraBase

/// The lab file: one row per measured value. Another AI fills it from PDFs, photos or notes; Hera also exports it.
/// Importing the same file again adds nothing.
public enum LabCSV {
    static let columns: [AIImportPrompt.Column] = [
        .init("date", "Day of the sample, YYYY-MM-DD.", required: true),
        .init("time", "Time of the sample, HH:MM, if known."),
        .init("marker", "Name of the test.", required: true),
        .init("value", "The number as printed."),
        .init("qualifier", "<, > or ~ if the report prints one."),
        .init("unit", "Unit as printed (mg/dl, mmol/l, µg/l, %)."),
        .init("ref_low", "Lower limit of the lab's range."),
        .init("ref_high", "Upper limit of the lab's range."),
        .init("ref_text", "Range or result in words."),
        .init("panel", "Section of the report (blood count, lipids)."),
        .init("lab", "Name of the laboratory."),
        .init("fasting", "yes, no or empty."),
        .init("note", "Anything else worth keeping."),
    ]

    static let rules = [
        "Copy value, unit and reference range exactly as printed. Don't convert units and don't calculate missing values.",
        "Decimal point, not comma (5.4). No thousands separators (245000). No unit in the value cell.",
        "date is the day the blood was taken, not the day of the report.",
        "\"<0.5\" becomes value 0.5 with qualifier <. Text results (\"negative\") go into ref_text with an empty value.",
        "If the range is only a limit like \"<5\", leave ref_low and ref_high empty and copy it into ref_text.",
        "marker: use a name from the list below if it is the same test; otherwise the name as printed. Never guess that two tests are the same.",
        "Do not include my name, date of birth, insurance number, address or doctor.",
        "No interpretation, no advice.",
    ]

    /// The text the person copies into another AI, together with the reports. English, because every AI follows it best.
    public static func prompt(library: LabLibrary = .shared) -> String {
        AIImportPrompt(
            appName: "Hera", task: "Turn my lab reports (PDF, photo, table or notes) into one row per measured value.",
            columns: columns, rules: rules, existingNames: [("Markers", library.promptNames)],
            exampleRows: [["2030-01-07", "07:40", "HbA1c", "5.2", "", "%", "4.0", "5.6", "", "Sugar", "Sample Lab", "yes", ""],
                          ["2030-01-07", "07:40", "CRP", "0.5", "<", "mg/dl", "", "", "<0.5", "Inflammation", "Sample Lab", "yes", ""]]).text
    }

    // MARK: Import

    public enum SkipReason: String, Codable, Sendable {
        case noHeader, noMarker, noDate, noValue, tooManyCells

        public var text: String {
            switch self {
            case .noHeader: tr("the first line with the column names is missing", "die erste Zeile mit den Spaltennamen fehlt")
            case .noMarker: tr("no name of a test", "kein Name eines Tests")
            case .noDate: tr("no readable date", "kein lesbares Datum")
            case .noValue: tr("no value", "kein Wert")
            case .tooManyCells: tr("too many cells, perhaps a decimal comma", "zu viele Zellen, vielleicht ein Beistrich in einer Zahl")
            }
        }
    }

    public struct Skipped: Equatable, Sendable {
        /// As a spreadsheet counts, the header is row 1.
        public var row: Int
        public var reason: SkipReason
        /// Set when several files are read together.
        public var file: String?

        public var text: String { (file.map { $0 + ", " } ?? "") + tr("Row \(row): ", "Zeile \(row): ") + reason.text }
    }

    public struct Import: Equatable, Sendable {
        /// One per sample, for the same review screen as a scanned report.
        public var drafts: [LabDraft]
        public var skipped: [Skipped]

        /// Applies every draft in turn.
        public func apply(to reports: [LabReport]) -> [LabReport] {
            drafts.reduce(reports) { reports, draft in
                var draft = draft
                draft.match(with: reports)
                return draft.apply(to: reports)
            }
        }
    }

    private enum Column: CaseIterable { case date, time, marker, value, qualifier, unit, low, high, text, panel, lab, fasting, note }

    /// Header names in the forms other AIs and spreadsheets use, as `LabText.key`.
    private static let headerNames: [String: Column] = {
        let names: [Column: [String]] = [
            .date: ["date", "datum", "day", "tag", "abnahme", "abnahmedatum", "collected", "collectiondate", "sampledate"],
            .time: ["time", "zeit", "uhrzeit", "abnahmezeit"],
            .marker: ["marker", "test", "name", "parameter", "analyse", "analyte", "analyt", "biomarker", "laborwert", "untersuchung", "bezeichnung"],
            .value: ["value", "wert", "result", "ergebnis", "resultat", "messwert"],
            .qualifier: ["qualifier", "sign", "zeichen", "vorzeichen", "operator"],
            .unit: ["unit", "units", "einheit", "einheiten"],
            .low: ["reflow", "low", "min", "lowerlimit", "untergrenze", "referenzmin", "refmin", "referenzuntergrenze"],
            .high: ["refhigh", "high", "max", "upperlimit", "obergrenze", "referenzmax", "refmax", "referenzobergrenze"],
            .text: ["reftext", "reference", "referencerange", "range", "referenz", "referenzbereich", "normbereich", "normalwert"],
            .panel: ["panel", "section", "group", "gruppe", "abschnitt", "kategorie", "category"],
            .lab: ["lab", "labor", "laboratory", "laboratorium"],
            .fasting: ["fasting", "nuchtern", "fasted"],
            .note: ["note", "notes", "notiz", "kommentar", "comment", "bemerkung", "hinweis"],
        ]
        return Dictionary(names.flatMap { column, list in list.map { ($0, column) } }, uniquingKeysWith: { first, _ in first })
    }()

    /// Reads a file or a pasted answer: any usual delimiter, German headers and dates, decimal comma, "<0.5" in the value cell, text around
    /// the table. `parser` brings library, person and today.
    public static func read(_ text: String, parser: LabReportParser, existing: [LabReport] = []) -> Import {
        guard let table = table(in: text) else { return Import(drafts: [], skipped: [Skipped(row: 1, reason: .noHeader)]) }
        var skipped: [Skipped] = []
        var records: [(record: [Column: String], raw: String)] = []
        for (index, cells) in table.rows.enumerated() {
            let row = index + 2
            if cells.dropFirst(table.header.count).contains(where: { !$0.isEmpty }) { skipped.append(Skipped(row: row, reason: .tooManyCells)); continue }
            var record: [Column: String] = [:]
            for (column, cell) in zip(table.header, cells) { if let column, !cell.isEmpty { record[column] = cell } }
            // A file made of several parts repeats its header.
            guard !record.isEmpty, columns(of: cells).compactMap({ $0 }).count < max(2, record.count) else { continue }
            guard record[.marker] != nil else { skipped.append(Skipped(row: row, reason: .noMarker)); continue }
            guard record[.value] != nil || record[.text] != nil else { skipped.append(Skipped(row: row, reason: .noValue)); continue }
            guard let date = record[.date], !LabHeader.dates(in: date).isEmpty else { skipped.append(Skipped(row: row, reason: .noDate)); continue }
            records.append((record, cells.filter { !$0.isEmpty }.joined(separator: "  ")))
        }
        let numbers = records.flatMap { entry in [Column.value, .low, .high, .text].compactMap { entry.record[$0] } }
        let decimal = LabNumbers.decimalSign(in: numbers, fallback: .point)

        struct Sample: Hashable { var date: String, time: ClockTime?, lab: String }
        var order: [Sample] = []
        var groups: [Sample: [(record: [Column: String], raw: String)]] = [:]
        for entry in records {
            let date = entry.record[.date] ?? ""
            let time = entry.record[.time].flatMap { ClockTime($0) } ?? LabHeader.dates(in: date).first?.time
            let sample = Sample(date: LabHeader.dates(in: date).first?.day.text ?? date, time: time, lab: LabText.key(entry.record[.lab] ?? ""))
            if groups[sample] == nil { order.append(sample) }
            groups[sample, default: []].append(entry)
        }
        let drafts = order.compactMap { sample -> LabDraft? in
            guard let group = groups[sample], let first = group.first, let date = LabHeader.dates(in: first.record[.date] ?? "").first else { return nil }
            var draft = parser.draft(day: date.day, time: sample.time, lab: first.record[.lab], fasting: group.lazy.compactMap { yesNo($0.record[.fasting]) }.first,
                                     rows: group.map { (cells($0.record), $0.raw, $0.record[.panel], $0.record[.note]) }, decimalSign: decimal)
            if let other = date.other {
                draft.issues.append(.dateAmbiguous)
                draft.dayCandidates = [date.day, other].filter { $0 <= parser.today }
                draft.day = nil
            }
            draft.match(with: existing)
            return draft
        }
        return Import(drafts: drafts, skipped: skipped)
    }

    /// One file or pasted text: a table with a header is read exactly, anything else line by line, like the text of a report. Every file has
    /// columns of its own, so several are never joined before they are read.
    public static func readAny(_ text: String, file: String? = nil, parser: LabReportParser, existing: [LabReport] = [], fileHash: String? = nil) -> Import {
        var found = read(text, parser: parser, existing: existing)
        if found.drafts.isEmpty, found.skipped.first?.reason == .noHeader {
            let lines = text.split(whereSeparator: \.isNewline).map(String.init)
            found = Import(drafts: [parser.draft(lines: lines, existing: existing, fileHash: fileHash)], skipped: [])
        }
        for index in found.skipped.indices { found.skipped[index].file = file }
        return found
    }

    private static func cells(_ record: [Column: String]) -> LabCells {
        let text = record[.text] ?? ""
        // Without a value "<4" is only the range. Words and dilutions are a result.
        let words = record[.value] == nil ? LabLineReader.words(in: text) : nil
        let limits = [record[.low], record[.high]]
        let range = switch (limits[0], limits[1]) {
        case (let low?, let high?): low + " - " + high
        case (nil, let high?): (high.first == "<" ? "" : "<= ") + high
        case (let low?, nil): (low.first == ">" ? "" : ">= ") + low
        case (nil, nil): words == nil ? text : ""
        }
        let value = record[.value].map { value in
            let sign = record[.qualifier] ?? ""
            return value.hasPrefix(sign) ? value : sign + value
        }
        return LabCells(name: record[.marker] ?? "", value: value ?? words ?? "", unit: record[.unit] ?? "", range: range)
    }

    private static func yesNo(_ text: String?) -> Bool? {
        switch LabText.key(text ?? "") {
        case "yes", "y", "ja", "j", "true", "wahr", "1", "x": true
        case "no", "n", "nein", "false", "falsch", "0": false
        default: nil
        }
    }

    private static func columns(of cells: [String]) -> [Column?] { cells.map { headerNames[LabText.key($0)] } }

    /// The part of the text that is the table, even with "Here is your file" above it or code fences around it.
    private static func table(in text: String) -> (header: [Column?], rows: [[String]])? {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        for (index, line) in lines.enumerated().prefix(200) where !line.isEmpty {
            let delimiter = CSV.detectDelimiter(line)
            guard let cells = CSV.parse(line, delimiter: delimiter).first else { continue }
            let header = columns(of: cells)
            guard header.contains(.marker), header.contains(.value) || header.contains(.date) else { continue }
            let body = lines[(index + 1)...].prefix { !$0.hasPrefix("```") }.joined(separator: "\n")
            return (header, CSV.parse(body, delimiter: delimiter))
        }
        return nil
    }

    // MARK: Export

    /// Every measured value of all reports, oldest first. Calculated values are left out: Hera calculates them again.
    public static func export(_ reports: [LabReport], library: LabLibrary = .shared) -> String {
        let rows = reports.sorted { ($0.day, $0.time ?? ClockTime(minutes: 0)) < ($1.day, $1.time ?? ClockTime(minutes: 0)) }.flatMap { report in
            report.results.filter { !$0.origin.isComputed && !($0.value == nil && $0.textResult == nil) }.map { result -> [String] in
                // "<5" as a limit excludes 5 itself. The number columns can't say that, the text can.
                let isExclusive = result.value != nil && (result.low == nil) != (result.high == nil) && !(result.lowInclusive && result.highInclusive)
                let limit = result.high.map { "<" + plain($0) } ?? result.low.map { ">" + plain($0) } ?? ""
                return [report.day.text, report.time?.text ?? "", name(of: result, library), result.value.map(plain) ?? "", result.qualifier?.rawValue ?? "",
                        result.unit ?? "", isExclusive ? "" : result.low.map(plain) ?? "", isExclusive ? "" : result.high.map(plain) ?? "",
                        isExclusive ? limit : result.textResult ?? "", result.section ?? "", report.lab ?? "",
                        report.fasting.map { $0 ? "yes" : "no" } ?? "", result.note ?? ""]
            }
        }
        return CSV.write([columns.map(\.name)] + rows)
    }

    /// The printed name if Hera finds the marker by it again, else the library's name.
    private static func name(of result: LabResult, _ library: LabLibrary) -> String {
        guard let id = result.markerId, let marker = library[id] else { return result.printedName }
        guard let found = library.marker(named: result.printedName), found.id == id || found.unitSiblings.contains(id) else { return marker.names.en }
        return result.printedName
    }

    /// A number without exponent and with a decimal point. Exactly three decimals get a zero behind them: "1.234" could be read as 1234.
    static func plain(_ value: Double) -> String {
        guard value.isFinite else { return "" }
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        var text = "\(value)"
        if text.contains("e") {
            text = String(format: "%.12f", value)
            while text.hasSuffix("0") { text.removeLast() }
        }
        return text.split(separator: ".").last?.count == 3 ? text + "0" : text
    }
}
