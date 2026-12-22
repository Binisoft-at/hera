import Foundation
import HeraBase

/// A report as Hera understood it, before the person confirmed it. Nothing is stored until `apply(to:)`.
public struct LabDraft: Equatable, Identifiable, Sendable {
    public var id: UUID
    /// The day the sample was taken. nil = the person has to enter it.
    public var day: DayKey?
    public var time: ClockTime?
    public var lab: String?
    public var fasting: Bool?
    public var rows: [LabDraftRow]
    public var decimalSign: LabDecimalSign
    public var issues: [LabDraftIssue]
    /// Dates from the report to choose from. Never the birth date.
    public var dayCandidates: [DayKey]
    /// Other samples in the same table. Read them by passing one as `sampleDay`.
    public var otherDays: [DayKey]
    /// Lines that are no results: headings, addresses, page numbers. Only counted, their text is gone.
    public var leftOutLines: Int
    public var sourceFileHash: String?

    public init(id: UUID, day: DayKey? = nil, time: ClockTime? = nil, lab: String? = nil, fasting: Bool? = nil, rows: [LabDraftRow] = [],
                decimalSign: LabDecimalSign = .point, issues: [LabDraftIssue] = [], dayCandidates: [DayKey] = [], otherDays: [DayKey] = [],
                leftOutLines: Int = 0, sourceFileHash: String? = nil) {
        self.id = id
        self.day = day
        self.time = time
        self.lab = lab
        self.fasting = fasting
        self.rows = rows
        self.decimalSign = decimalSign
        self.issues = issues
        self.dayCandidates = dayCandidates
        self.otherDays = otherDays
        self.leftOutLines = leftOutLines
        self.sourceFileHash = sourceFileHash
    }
}

/// What needs a look above the list.
public enum LabDraftIssue: String, Codable, CaseIterable, Sendable {
    case dateMissing, dateInFuture, dateAmbiguous, dateOfReport, severalDates, tiltedPhoto, nothingFound, sameFile

    public var text: String {
        switch self {
        case .dateMissing: tr("Which day was the sample taken?", "An welchem Tag war die Abnahme?")
        case .dateInFuture: tr("The date is in the future. Please enter the day of the sample.",
                               "Das Datum liegt in der Zukunft. Bitte gib den Tag der Abnahme ein.")
        case .dateAmbiguous: tr("Day and month can be read in two ways. Please check the date.",
                                "Tag und Monat sind nicht eindeutig. Bitte prüf das Datum.")
        case .dateOfReport: tr("This is the date of the report. The sample may have been taken earlier.",
                               "Das ist das Datum des Befunds. Die Abnahme war vielleicht früher.")
        case .severalDates: tr("The report shows more than one sample. Hera read the newest.",
                               "Der Befund zeigt mehrere Abnahmen. Hera hat die neueste gelesen.")
        case .tiltedPhoto: tr("The photo is tilted. Please check that each value stands beside the right test.",
                              "Das Foto ist schief. Bitte prüf, ob jeder Wert beim richtigen Test steht.")
        case .nothingFound: tr("No lab values found.", "Keine Laborwerte gefunden.")
        case .sameFile: tr("You already imported this file.", "Diese Datei hast du schon importiert.")
        }
    }
}

/// The same test in a report that is already stored.
public struct LabDuplicate: Equatable, Sendable {
    public var reportId: UUID
    public var result: LabResult
    /// Same value too: nothing to do.
    public var isSame: Bool
}

public struct LabDraftRow: Equatable, Identifiable, Sendable {
    public enum Review: String, Sendable {
        /// Ticked.
        case ready
        /// Orange. The person looks at it and taps.
        case check
        /// Not ticked: no marker, no value or too much doubt.
        case open
    }

    public enum Choice: String, Sendable { case keepExisting, replace, keepBoth }

    public var result: LabResult
    /// 0…1.
    public var confidence: Double
    /// Whether it will be saved. Only rows Hera is sure about start ticked.
    public var isIncluded: Bool
    /// True after the person edited or confirmed the row.
    public var isConfirmed = false
    /// True when a model said which test this is and Hera found nothing against it.
    public var isAssigned = false
    /// The parts as text, for the edit form.
    public var cells: LabCells
    /// The line as it was read, to compare with the paper. Lives only as long as the draft.
    public var sourceText: String
    public var box: LabBox?
    /// Markers with a similar name, for a line Hera doesn't know. At most three.
    public var suggestions: [String]
    public var duplicate: LabDuplicate?
    /// What to do when a stored report has another value for the same sample.
    public var choice = Choice.keepExisting

    public var id: UUID { result.id }

    public var review: Review {
        guard result.value != nil || result.textResult != nil else { return .open }
        if isConfirmed || confidence >= 0.9 { return .ready }
        return confidence >= 0.5 ? .check : .open
    }

    /// A row without a value can't be ticked.
    public var canBeIncluded: Bool { result.value != nil || result.textResult != nil }

    /// Whether `apply` will write it.
    var isWritten: Bool { isIncluded && canBeIncluded && duplicate?.isSame != true && (duplicate == nil || choice != .keepExisting) }
}

extension LabResult {
    /// The name to remember for this marker. "Nitrit" under the heading "Harn" is learned as "Nitrit im Harn", so that it never counts for
    /// blood. nil when Hera finds the marker by herself.
    public func nameToLearn(_ library: LabLibrary) -> String? {
        guard let markerId, let marker = library[markerId], !printedName.isEmpty else { return nil }
        let place = LabLineReader.place(of: self)
        let name = marker.specimen == .blood || LabWords(printedName).place != nil ? printedName : printedName + place.words
        return library.marker(named: name) == nil ? name : nil
    }
}

extension LabDraft {
    /// The person looked at an orange row and says it is right.
    public mutating func confirm(_ rowID: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == rowID }), rows[index].canBeIncluded else { return }
        rows[index].isConfirmed = true
        rows[index].isIncluded = true
    }

    /// Looks for the same test in stored reports: same marker, same day, and same time and laboratory where both are known.
    /// Call it again after day, time, laboratory or a row changed.
    public mutating func match(with reports: [LabReport]) {
        issues.removeAll { $0 == .sameFile }
        if let sourceFileHash, reports.contains(where: { $0.sourceFileHash == sourceFileHash }) { issues.append(.sameFile) }
        let sameSample = reports.filter(isSameSample)
        for index in rows.indices {
            let result = rows[index].result
            let found = sameSample.lazy.compactMap { report in
                report.results.first { LabDraft.isSameTest($0, result) }
                    .map { LabDuplicate(reportId: report.id, result: $0, isSame: LabDraft.isSameValue($0, result)) }
            }
            // An exact twin wins over a different value in another report of that day.
            rows[index].duplicate = found.first { $0.isSame } ?? found.first
        }
    }

    private func isSameSample(_ report: LabReport) -> Bool {
        guard report.day == day else { return false }
        if let a = report.time, let b = time, a != b { return false }
        if let a = report.lab, let b = lab, LabText.key(a) != LabText.key(b) { return false }
        return true
    }

    static func isSameTest(_ a: LabResult, _ b: LabResult) -> Bool {
        // One of the two may be from a time when Hera didn't know the test yet.
        if a.markerId != nil, b.markerId != nil { return a.markerId == b.markerId }
        return LabText.key(a.printedName) == LabText.key(b.printedName) && LabUnitText.key(a.unit ?? "") == LabUnitText.key(b.unit ?? "")
    }

    /// The same number in the same unit, or within 1 % after a conversion (printed values are rounded).
    static func isSameValue(_ a: LabResult, _ b: LabResult) -> Bool {
        guard a.qualifier == b.qualifier else { return false }
        guard let x = a.value, let y = b.value else {
            return a.value == nil && b.value == nil && LabText.key(a.textResult ?? "") == LabText.key(b.textResult ?? "")
        }
        if LabUnitText.key(a.unit ?? "") == LabUnitText.key(b.unit ?? "") { return abs(x - y) <= 1e-9 * max(abs(x), abs(y)) }
        guard let p = a.canonical, let q = b.canonical else { return false }
        return abs(p - q) <= 0.01 * max(abs(p), abs(q))
    }

    public var newCount: Int { rows.filter { $0.isWritten }.count }
    public var sameCount: Int { rows.filter { $0.duplicate?.isSame == true }.count }
    public var conflictCount: Int { rows.filter { $0.duplicate?.isSame == false }.count }
    /// Rows that still wait for a look.
    public var openCount: Int { rows.filter { !$0.isIncluded && $0.duplicate?.isSame != true && $0.review != .ready }.count }

    public var canSave: Bool { day != nil && newCount > 0 }

    /// "38 new, 4 already there, 2 to check". For the button and for the result text.
    public var summary: String {
        var parts: [String] = []
        if newCount > 0 { parts.append(tr("\(newCount) new", "\(newCount) neu")) }
        if sameCount > 0 { parts.append(tr("\(sameCount) already there", "\(sameCount) schon vorhanden")) }
        if openCount > 0 { parts.append(tr("\(openCount) to check", "\(openCount) zu prüfen")) }
        return parts.isEmpty ? tr("Nothing to import", "Nichts zu importieren") : parts.joined(separator: ", ")
    }

    /// Names that were assigned, by hand or by a model (name as printed → marker id). Store them for `LabLibrary.adding(personalNames:)`.
    public func learnedNames(_ library: LabLibrary = .shared) -> [String: String] {
        rows.filter { $0.isIncluded && ($0.isConfirmed || $0.isAssigned) }.reduce(into: [:]) { names, row in
            if let name = row.result.nameToLearn(library), let id = row.result.markerId { names[name] = id }
        }
    }

    /// The stored reports with this draft added. Values of a sample that is already stored go into its report, so that Hera can
    /// calculate with all of them. Unchanged when there is no day or nothing to write.
    public func apply(to reports: [LabReport]) -> [LabReport] {
        guard let day, canSave else { return reports }
        var reports = reports
        var added: [LabResult] = []
        var second: [LabResult] = []
        for row in rows where row.isWritten {
            guard let duplicate = row.duplicate else { added.append(row.result); continue }
            if row.choice == .keepBoth {
                second.append(row.result)
            } else if let report = reports.firstIndex(where: { $0.id == duplicate.reportId }),
                      let index = reports[report].results.firstIndex(where: { $0.id == duplicate.result.id }) {
                reports[report].results[index] = row.result
            }
        }
        if !added.isEmpty {
            if let index = reports.firstIndex(where: isSameSample) {
                reports[index].results += added
                reports[index].time = reports[index].time ?? time
                reports[index].lab = reports[index].lab ?? lab
                reports[index].fasting = reports[index].fasting ?? fasting
                reports[index].sourceFileHash = reports[index].sourceFileHash ?? sourceFileHash
            } else {
                reports.append(LabReport(id: id, day: day, time: time, lab: lab, fasting: fasting, results: added, sourceFileHash: sourceFileHash))
            }
        }
        if !second.isEmpty {
            // Two values for one test need two reports. The id stays free when the first part created one.
            let isTaken = reports.contains { $0.id == id }
            reports.append(LabReport(id: isTaken ? LabCalculator.stableID(id, "second") : id, day: day, time: time, lab: lab, fasting: fasting,
                                     results: second, sourceFileHash: sourceFileHash))
        }
        return reports
    }
}
