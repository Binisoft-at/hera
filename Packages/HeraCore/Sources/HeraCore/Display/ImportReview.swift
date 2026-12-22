import BinisoftKitCore
import Foundation
import HeraBase
import HeraJournal
import HeraLabs
import HeraPrograms

/// What is already in Hera, as plain values, so that a file can be read and compared away from the main thread.
public struct ImportContext: Sendable {
    /// Own programs, sessions, goals, experiments, questions and measurements.
    public var known: HeraFile
    public var factors: FactorBook
    public var answers: [JournalAnswer]
    public var notes: [DayKey: String]
    public var modes: [DayKey: DayMode]
    public var parser: LabReportParser
    public var reports: [LabReport]
    public var strength: [StrengthSession]
    public var timeZone: TimeZone

    public init(known: HeraFile, factors: FactorBook, answers: [JournalAnswer], notes: [DayKey: String], modes: [DayKey: DayMode] = [:],
                parser: LabReportParser, reports: [LabReport], strength: [StrengthSession], timeZone: TimeZone = .current) {
        self.known = known
        self.factors = factors
        self.answers = answers
        self.notes = notes
        self.modes = modes
        self.parser = parser
        self.reports = reports
        self.strength = strength
        self.timeZone = timeZone
    }
}

/// Everything a file or a pasted text holds, compared with what is already there. Nothing is saved before the person has seen it.
public struct ImportReview: Sendable {
    public enum Kind: String, CaseIterable, Identifiable, Sendable {
        case program, session, goal, experiment, factor, measurement, journal, lab, strength
        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .program: tr("Programs", "Programme")
            case .session: tr("Sessions", "Einheiten")
            case .goal: tr("Goals", "Ziele")
            case .experiment: tr("Experiments", "Experimente")
            case .factor: tr("Journal questions", "Journal-Fragen")
            case .measurement: tr("Measurements", "Messwerte")
            case .journal: tr("Journal", "Journal")
            case .lab: tr("Lab values", "Laborwerte")
            case .strength: tr("Gym sessions", "Krafttrainings")
            }
        }
    }

    public enum Change: Sendable { case new, changed, same }

    public enum Content: Sendable {
        case record(HeraFilePlan.Record)
        case strength(StrengthSession)
        /// Place of the row in `labs`.
        case lab(draft: Int, row: UUID)
    }

    public struct Item: Identifiable, Sendable {
        public let id: String
        public let kind: Kind
        public let title: String
        public let detail: String
        public let change: Change
        public let content: Content
        /// Worth a look before it is saved. Starts without a tick.
        public let isUncertain: Bool
        public var isChosen: Bool

        init(id: String, kind: Kind, title: String, detail: String, change: Change, content: Content, isUncertain: Bool = false) {
            self.id = id
            self.kind = kind
            self.title = title
            self.detail = detail
            self.change = change
            self.content = content
            self.isUncertain = isUncertain
            isChosen = change != .same && !isUncertain
        }
    }

    public internal(set) var items: [Item] = []
    /// What the file reader noticed, with line numbers.
    public internal(set) var problems: [FileProblem] = []
    /// Text to copy back to the AI that wrote the file.
    public internal(set) var repairMessage: String?
    /// What is left out and why, in plain words.
    public internal(set) var remarks: [String] = []
    public internal(set) var labs: LabCSV.Import?
    /// The lab part as a table, for the page that checks lab reports row by row.
    public internal(set) var labText: String?
    /// Some lab values wait for the page that checks lab reports.
    public internal(set) var needsLabCheck = false
    /// Not a table, but it looks like the text of a lab report.
    public internal(set) var looksLikeReport = false

    public var isEmpty: Bool { items.isEmpty }
    public var kinds: [Kind] { Kind.allCases.filter { kind in items.contains { $0.kind == kind } } }
    public func items(_ kind: Kind) -> [Item] { items.filter { $0.kind == kind } }
    public func count(_ change: Change) -> Int { items.count { $0.change == change } }
    public var chosenCount: Int { items.count(where: \.isChosen) }

    public mutating func choose(_ id: String, _ isChosen: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].change != .same else { return }
        items[index].isChosen = isChosen
    }

    public mutating func chooseAll(_ kind: Kind, _ isChosen: Bool) {
        for index in items.indices where items[index].kind == kind && items[index].change != .same { items[index].isChosen = isChosen }
    }

    // MARK: What gets saved

    /// The chosen part of the file, without lab values.
    public var chosenFile: HeraFile {
        var file = HeraFile()
        for item in items where item.isChosen {
            guard case .record(let record) = item.content else { continue }
            switch record {
            case .program(let program): file.programs.append(program)
            case .session(let session): file.sessions.append(session)
            case .goal(let goal): file.goals.append(goal)
            case .experiment(let plan): file.experiments.append(plan)
            case .factor(let factor): file.factors.append(factor)
            case .measurement(let entry): file.measurements.append(entry)
            case .journal(let entry): file.journal.append(entry)
            case .lab, .unknown: break
            }
        }
        return file
    }

    public var chosenStrength: [StrengthSession] {
        items.compactMap { item in
            guard item.isChosen, case .strength(let session) = item.content else { return nil }
            return session
        }
    }

    /// The chosen lab values. nil when there are none.
    public var chosenLabs: LabCSV.Import? {
        guard var result = labs else { return nil }
        var chosen: [UUID: Change] = [:]
        for item in items where item.isChosen { if case .lab(_, let row) = item.content { chosen[row] = item.change } }
        guard !chosen.isEmpty else { return nil }
        for draft in result.drafts.indices {
            for row in result.drafts[draft].rows.indices {
                let change = chosen[result.drafts[draft].rows[row].id]
                result.drafts[draft].rows[row].isIncluded = change != nil
                if change == .changed { result.drafts[draft].rows[row].choice = .replace }
            }
        }
        return result
    }
}

// MARK: - Reading

public extension ImportReview {
    /// Reads any text Hera understands: a Hera file or the whole answer of another AI, a table of lab values, or George's training log.
    static func read(_ text: String, context: ImportContext) -> ImportReview {
        if StrengthFile.matches(text) { return strength(StrengthFile.read(text, timeZone: context.timeZone), context: context) }
        let reading = HeraFileImporter.read(text)
        guard reading.file.isEmpty else { return file(reading, context: context) }
        var review = ImportReview()
        let table = LabCSV.read(text, parser: context.parser, existing: context.reports)
        if table.drafts.contains(where: { !$0.rows.isEmpty }) {
            review.take(table, text: text)
            return review
        }
        review.problems = reading.problems
        review.repairMessage = reading.repairMessage
        let lines = text.split(whereSeparator: \.isNewline).prefix(400).map(String.init)
        review.looksLikeReport = !text.contains(HeraFileFormat.marker) && context.parser.draft(lines: lines).rows.count { $0.result.markerId != nil && $0.result.value != nil } >= 2
        return review
    }

    private static func file(_ reading: HeraFileReading, context: ImportContext) -> ImportReview {
        var review = ImportReview()
        review.problems = reading.problems
        review.repairMessage = reading.repairMessage
        var file = reading.file, known = context.known
        let book = context.factors.adding(file.factors.map(\.journalFactor))
        review.useOwnWords(&file, book: book)
        known.journal = JournalFile.entries(context.answers, modes: context.modes)
        let plan = HeraFilePlan(file, existing: known)
        for kind in HeraFilePlan.Kind.allCases {
            for entry in plan.entries(kind) {
                guard let place = Kind(entry.record.kind) else { continue }
                var change: Change = switch entry.action { case .create: .new; case .update: .changed; case .unchanged: .same }
                var detail = Self.detail(entry.record, book: book), title = entry.record.title
                switch entry.record {
                case .program(let program):
                    let removed = plan.removedItems(of: program).count
                    if change == .changed, removed > 0 {
                        detail += "\n" + tr("\(removed) parts of your version are gone in this one.", "\(removed) Teile deiner Fassung gibt es hier nicht mehr.")
                    }
                case .journal(let note) where note.factor.isEmpty:
                    title = tr("Note", "Notiz")
                    if (context.notes[note.day] ?? "").contains(note.text) { change = .same }
                case .journal(let answer) where answer.factor == JournalFile.modeKey:
                    title = tr("Kind of day", "Art des Tages")
                case .journal(let answer):
                    title = book[answer.factor]?.title.text ?? answer.factor
                case .measurement(let measurement):
                    title = measurement.metric.title
                default: break
                }
                review.items.append(Item(id: entry.key, kind: place, title: title, detail: detail, change: change, content: .record(entry.record)))
            }
        }
        if let table = reading.file.labImport(parser: context.parser, existing: context.reports) { review.take(table, text: reading.file.labCSV) }
        return review
    }

    /// Journal rows with the ids Hera uses, questions as she asks them, measurements without the time she doesn't keep. Otherwise the
    /// same file would look new every time.
    private mutating func useOwnWords(_ file: inout HeraFile, book: FactorBook) {
        var unknown: [String] = [], unfit = 0
        file.journal = file.journal.compactMap { entry in
            guard !entry.factor.isEmpty else { return entry.text.isEmpty ? nil : entry }
            if entry.factor == JournalFile.modeKey {
                guard let mode = JournalFile.mode(entry) else { unfit += 1; return nil }
                return PlanJournalEntry(day: entry.day, factor: entry.factor, answer: .word(mode.rawValue))
            }
            guard let factor = book.factor(named: entry.factor) else {
                if !unknown.contains(entry.factor) { unknown.append(entry.factor) }
                return nil
            }
            guard let value = entry.answer?.value(for: factor) else { unfit += 1; return nil }
            return PlanJournalEntry(day: entry.day, factor: factor.id, answer: PlanAnswer(value))
        }
        file.factors = file.factors.map { FactorPlan($0.journalFactor) }
        // Where a goal began is a health value. Hera finds it again in the history and never stores it with the goal, because goals are in iCloud.
        for index in file.goals.indices { file.goals[index].from = nil }
        file.measurements = file.measurements.map { MeasurementEntry(metric: $0.metric, day: $0.day, value: $0.value) }
        if !unknown.isEmpty {
            let names = unknown.prefix(6).joined(separator: ", ")
            remarks.append(tr("Hera has no journal question for: \(names). These rows are left out. Add a factor row with the same key and read the file again.",
                              "Zu diesen Namen gibt es keine Journal-Frage: \(names). Die Zeilen bleiben weg. Ergänze eine factor-Zeile mit demselben key und lies die Datei noch einmal ein."))
        }
        if unfit > 0 {
            remarks.append(unfit == 1 ? tr("One journal answer doesn't fit its question and is left out.", "Eine Journal-Antwort passt nicht zu ihrer Frage und bleibt weg.")
                : tr("\(unfit) journal answers don't fit their question and are left out.", "\(unfit) Journal-Antworten passen nicht zu ihrer Frage und bleiben weg."))
        }
    }

    // MARK: Lab values

    private mutating func take(_ table: LabCSV.Import, text: String?) {
        labs = table
        labText = text
        var withoutDay = 0, open = 0
        for (index, draft) in table.drafts.enumerated() {
            guard let day = draft.day else { withoutDay += draft.rows.count; continue }
            for row in draft.rows {
                guard row.canBeIncluded, row.review != .open else { open += 1; continue }
                let result = row.result, isSame = row.duplicate?.isSame == true
                let change: Change = isSame ? .same : row.duplicate == nil ? .new : .changed
                var value = result.printedValue.isEmpty ? result.textResult ?? "" : result.printedValue
                if let unit = result.unit, !unit.isEmpty { value += "\u{00A0}" + unit }
                var parts = [value, HeraFormat.day(day, withYear: true)]
                if let old = row.duplicate?.result, !isSame { parts.append(tr("so far \(old.printedValue)", "bisher \(old.printedValue)")) }
                items.append(Item(id: "lab|" + row.id.uuidString, kind: .lab, title: result.printedName, detail: parts.joined(separator: " · "), change: change,
                                  content: .lab(draft: index, row: row.id), isUncertain: row.review == .check && !row.isIncluded))
            }
        }
        if withoutDay > 0 {
            remarks.append(tr("For \(withoutDay) lab values the date can be read in two ways, for example 05/06. Check them under “Read a report”.",
                              "Bei \(withoutDay) Laborwerten ist das Datum nicht eindeutig, zum Beispiel 05/06. Prüf sie unter „Befund einlesen“."))
        }
        if open > 0 {
            remarks.append(open == 1 ? tr("Hera isn't sure about one lab value. Check it under “Read a report”.", "Bei einem Laborwert ist sich Hera nicht sicher. Prüf ihn unter „Befund einlesen“.")
                : tr("Hera isn't sure about \(open) lab values. Check them under “Read a report”.", "Bei \(open) Laborwerten ist sich Hera nicht sicher. Prüf sie unter „Befund einlesen“."))
        }
        remarks += table.skipped.prefix(20).map(\.text)
        needsLabCheck = withoutDay + open > 0
    }

    // MARK: George's log

    private static func strength(_ reading: StrengthFile.Reading, context: ImportContext) -> ImportReview {
        var review = ImportReview()
        let known = Dictionary(context.strength.map { ($0.id, $0) }) { first, _ in first }
        for session in reading.sessions.reversed() {
            let change: Change
            if let old = known[session.id] { change = old == session ? .same : .changed } else {
                // The same training can already be here from another file, with another id.
                change = context.strength.contains { abs($0.start.timeIntervalSince(session.start)) < 15 * 60 } ? .same : .new
            }
            let day = DayKey(session.start, timeZone: context.timeZone), exercises = Set(session.sets.map(\.exercise)).count
            let detail = [HeraFormat.day(day, withYear: true), exercises == 1 ? tr("1 exercise", "1 Übung") : tr("\(exercises) exercises", "\(exercises) Übungen"),
                          session.sets.count == 1 ? tr("1 set", "1 Satz") : tr("\(session.sets.count) sets", "\(session.sets.count) Sätze")]
            review.items.append(Item(id: "strength|" + session.id.uuidString, kind: .strength, title: session.title.isEmpty ? tr("Gym session", "Krafttraining") : session.title,
                                     detail: detail.joined(separator: " · "), change: change, content: .strength(session)))
        }
        if reading.otherActivities > 0 {
            review.remarks.append(tr("\(reading.otherActivities) activities without sets, such as runs or tennis, come from Apple Health and are left out here.",
                                     "\(reading.otherActivities) Aktivitäten ohne Sätze, etwa Läufe oder Tennis, kommen aus Apple Health und bleiben hier weg."))
        }
        if reading.leftOutSets > 0 {
            review.remarks.append(tr("\(reading.leftOutSets) planned sets weren't done and don't count.", "\(reading.leftOutSets) geplante Sätze wurden nicht gemacht und zählen nicht."))
        }
        if !reading.unknownExercises.isEmpty {
            let names = reading.unknownExercises.prefix(8).joined(separator: ", ")
            review.remarks.append(tr("Hera doesn't know the muscles of: \(names). These sets count for Strain, not for a muscle.",
                                     "Bei diesen Übungen kennt Hera die Muskeln nicht: \(names). Die Sätze zählen für die Belastung, aber für keinen Muskel."))
        }
        if !reading.unreadableLines.isEmpty {
            let lines = reading.unreadableLines.prefix(8).map(String.init).joined(separator: ", ")
            review.remarks.append(tr("The day can't be read in line \(lines).", "In Zeile \(lines) ist der Tag nicht lesbar."))
        }
        return review
    }

    // MARK: Details

    private static func detail(_ record: HeraFilePlan.Record, book: FactorBook) -> String {
        switch record {
        case .program(let program):
            var parts: [String] = []
            if let weeks = program.weekCount { parts.append(weeks == 1 ? tr("1 week", "1 Woche") : tr("\(weeks) weeks", "\(weeks) Wochen")) }
            let sessions = Set(program.items(of: .session).map(\.key)).count, others = Set(program.items.filter { $0.kind != .session }.map(\.key)).count
            if sessions > 0 { parts.append(sessions == 1 ? tr("1 session", "1 Einheit") : tr("\(sessions) sessions", "\(sessions) Einheiten")) }
            if others > 0 { parts.append(others == 1 ? tr("1 other part", "1 weiterer Teil") : tr("\(others) other parts", "\(others) weitere Teile")) }
            if !program.rules.isEmpty { parts.append(program.rules.count == 1 ? tr("1 rule", "1 Regel") : tr("\(program.rules.count) rules", "\(program.rules.count) Regeln")) }
            return parts.joined(separator: " · ")
        case .session(let session):
            var parts: [String] = []
            if let seconds = session.plannedSeconds { parts.append(HeraFormat.duration(minutes: max(1, (seconds / 60).rounded()))) }
            if !session.steps.isEmpty { parts.append(session.steps.count == 1 ? tr("1 step", "1 Schritt") : tr("\(session.steps.count) steps", "\(session.steps.count) Schritte")) }
            if session.hasVoice { parts.append(tr("with voice", "mit Stimme")) }
            return parts.joined(separator: " · ")
        case .goal(let goal):
            return [goal.metric.title, goal.goal.text(goal.metric), goal.by.map { tr("by \(HeraFormat.day($0, withYear: true))", "bis \(HeraFormat.day($0, withYear: true))") } ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " · ")
        case .experiment(let plan):
            let days = plan.baselineDays + plan.testDays
            return [book.factor(named: plan.factor)?.title.text ?? plan.factor, plan.outcome.title, tr("\(days) days", "\(days) Tage")].joined(separator: " · ")
        case .factor(let factor):
            return switch factor.kind {
            case .toggle: tr("Yes or no", "Ja oder Nein")
            case .number: factor.unit.isEmpty ? tr("A number", "Eine Zahl") : tr("A number, in \(factor.unit)", "Eine Zahl, in \(factor.unit)")
            case .scale: tr("A scale", "Eine Skala")
            case .time: tr("A time", "Eine Uhrzeit")
            }
        case .measurement(let entry): return "\(entry.metric.text(entry.value)) · \(HeraFormat.day(entry.day, withYear: true))"
        case .journal(let entry):
            let day = HeraFormat.day(entry.day, withYear: true)
            if entry.factor.isEmpty { return day + " · " + entry.text }
            if let mode = JournalFile.mode(entry) { return mode.title + " · " + day }
            guard let factor = book[entry.factor] else { return day }
            return factor.text(entry.answer?.value(for: factor)) + " · " + day
        case .lab, .unknown: return ""
        }
    }
}

private extension ImportReview.Kind {
    init?(_ kind: HeraFilePlan.Kind) {
        switch kind {
        case .program: self = .program
        case .session: self = .session
        case .goal: self = .goal
        case .experiment: self = .experiment
        case .factor: self = .factor
        case .measurement: self = .measurement
        case .journal: self = .journal
        case .lab, .unknown: return nil
        }
    }
}

public extension ProgramItem {
    /// Something is spoken in this session.
    var hasVoice: Bool { !guide.say.isEmpty || steps.contains { !$0.guide.say.isEmpty } }
}
