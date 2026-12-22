import BinisoftKitCore
import HeraBase
import HeraJournal
import HeraLabs
import HeraPrograms

/// The journal in the words of a Hera file, to compare it with a new file and to take it along.
public enum JournalFile {
    /// Own answers, notes and kinds of day, oldest first. What Hera measured is left out: it is measured again.
    public static func entries(_ answers: [JournalAnswer], notes: [DayKey: String] = [:], modes: [DayKey: DayModeChoice] = [:]) -> [PlanJournalEntry] {
        // The same answer that counts in Hera.
        var valid: [String: JournalAnswer] = [:]
        for answer in answers where answer.source != .automatic {
            // A file doesn't say where an answer comes from, so one that counts for nothing here would count after reading it again.
            if answer.factorID == JournalCatalog.sickID, answer.isSick == nil { continue }
            if let known = valid[answer.id], !answer.beats(known) { continue }
            valid[answer.id] = answer
        }
        let rows = valid.values.map { PlanJournalEntry(day: $0.day, factor: $0.factorID, answer: PlanAnswer($0.value)) }
        let texts = notes.filter { !$0.value.isEmpty }.map { PlanJournalEntry(day: $0.key, text: $0.value) }
        let kinds = modes.map { PlanJournalEntry(day: $0.key, factor: DayModeChoice.fileKey, answer: .word($0.value.code)) }
        return (rows + texts + kinds).sorted { ($0.day, $0.factor) < ($1.day, $1.factor) }
    }
}

public extension HeraFile {
    /// Lab reports as rows of a Hera file. Hera reads them again with the same reader as every other report.
    static func labRows(_ reports: [LabReport], library: LabLibrary = .shared) -> [RawRow] {
        CSV.records(LabCSV.export(reports, library: library)).rows.map { row in RawRow(type: HeraRowType.lab.rawValue, cells: row.filter { !$0.value.isEmpty }) }
    }

    /// Only the things of one kind, for a file of its own.
    func only(_ kind: ImportReview.Kind) -> HeraFile {
        switch kind {
        case .program: HeraFile(programs: programs)
        case .session: HeraFile(sessions: sessions)
        case .goal: HeraFile(goals: goals)
        case .experiment: HeraFile(experiments: experiments)
        case .factor: HeraFile(factors: factors)
        case .measurement: HeraFile(measurements: measurements)
        case .journal: HeraFile(factors: factors, journal: journal)
        case .lab: HeraFile(labs: labs)
        case .strength: HeraFile()
        }
    }

    func count(_ kind: ImportReview.Kind) -> Int {
        switch kind {
        case .program: programs.count
        case .session: sessions.count
        case .goal: goals.count
        case .experiment: experiments.count
        case .factor: factors.count
        case .measurement: measurements.count
        case .journal: journal.count
        case .lab: labs.count
        case .strength: 0
        }
    }
}

public extension PlanJournalEntry {
    /// The kind of day this row sets. nil for every other row and for words Hera doesn't know.
    var dayMode: DayModeChoice? {
        guard DayModeChoice.isKey(factor), case .word(let word)? = answer else { return nil }
        return DayModeChoice(code: word)
    }
}

public extension PlanAnswer {
    /// The answer as a file writes it. Reading it again gives the same value.
    init(_ value: JournalValue) {
        switch value {
        case .yes: self = .yes
        case .no: self = .no
        case .amount(let number): self = .number(number)
        case .scale(let step): self = .number(Double(step))
        case .time(let time): self = .word(time.text)
        }
    }
}
