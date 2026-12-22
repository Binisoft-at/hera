import Foundation
import SwiftData
import BinisoftKit
import HeraCore

extension HeraStore {
    /// What a new file is compared with: everything of the same kind that is already here.
    var asFile: HeraFile {
        let own = programs.filter { !$0.isBuiltIn || $0.isRunning }.map(\.program)
        let plans = factors.custom.map { factor in FactorPlan(factor) }
        return HeraFile(programs: own, sessions: sessions.map(\.content), goals: goals.map(\.content), experiments: experiments.map(\.content), factors: plans,
                        measurements: measurements.map { MeasurementEntry(metric: $0.metric, day: $0.day, value: $0.value) })
    }

    /// Takes over a checked file, with gym sessions and lab values from tables of their own. One Undo takes everything back.
    func apply(_ file: HeraFile, strength: [StrengthSession] = [], labs table: LabCSV.Import? = nil) {
        let programKeys = file.programs.map(\.key), sessionKeys = file.sessions.map(\.key), goalKeys = file.goals.map(\.key), experimentKeys = file.experiments.map(\.key)
        let oldPrograms = programs.filter { programKeys.contains($0.id) && (!$0.isBuiltIn || $0.isRunning) }.map(\.program)
        let oldSessions = sessions.filter { sessionKeys.contains($0.key) }.map(\.content)
        let oldGoals = goals.filter { goalKeys.contains($0.key) }.map(\.content)
        let oldExperiments = experiments.filter { experimentKeys.contains($0.key) }.map(\.content)
        let questions = file.factors.map(\.journalFactor), newQuestions = questions.filter { factors[$0.id] == nil }
        let oldQuestions = questions.compactMap { factors[$0.id] }, hiddenQuestions = oldQuestions.filter { !isOn($0) }
        let labs = table ?? file.labImport(parser: LabReportParser(library: labLibrary, person: labPerson, today: DayKey(Date())), existing: labReports)
        let known = Dictionary(labReports.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        // The answers in the file can belong to its own questions.
        factors = factors.adding(questions)
        var imported: [String: JournalAnswer] = [:], days: [DayKey: DayNoteValue] = [:]
        let now = Date()
        for entry in file.journal {
            var day: DayNoteValue { get { days[entry.day] ?? notes[entry.day] ?? DayNoteValue() } set { days[entry.day] = newValue } }
            if let choice = entry.dayMode {
                day.choice = choice
                // As in `setMode`: an older answer that says the opposite would win. An answer in the file itself counts.
                if choice.isContradicted(by: journal.ownAnswer(JournalCatalog.sickID, on: entry.day)?.value) {
                    let answer = JournalAnswer(day: entry.day, factorID: JournalCatalog.sickID, value: choice.mode == .sick ? .yes : .no, source: .imported, changedAt: now)
                    if imported[answer.id] == nil { imported[answer.id] = answer }
                }
            } else if entry.factor.isEmpty {
                if !entry.text.isEmpty, !day.text.contains(entry.text) { day.text += (day.text.isEmpty ? "" : "\n") + entry.text }
            } else if let factor = factors.factor(named: entry.factor), let value = entry.answer?.value(for: factor) {
                // The check-in has its own record, wherever its answers come from.
                if let item = CheckIn.Item.allCases.first(where: { Self.factorID($0) == factor.id }) {
                    if case .scale(let step) = value { day.checkIn[item] = step }
                } else {
                    let answer = JournalAnswer(day: entry.day, factorID: factor.id, value: value, source: .imported, changedAt: now)
                    imported[answer.id] = answer
                }
            }
        }
        var touched = file.measurements.map(\.day) + strength.map { DayKey($0.start) }
        touched += imported.values.map(\.day)
        touched += days.keys
        if labs != nil { touched.append(DayKey(now)) }
        let change = touched.min().map { DataChange.scores(from: $0) } ?? .patterns

        var undo: [() -> Void] = []
        together(change) {
            questions.forEach(saveFactor)
            file.programs.forEach(saveProgram)
            file.sessions.forEach(saveSession)
            file.goals.forEach { saveGoal($0) }
            file.experiments.forEach { saveExperiment($0, startingOn: nil) }
            undo = [write(file.measurements), write(strength), write(labs?.apply(to: labReports).filter { known[$0.id] != $0 } ?? []),
                    write(Array(imported.values)), write(days)]
        }

        let count = file.programs.count + file.sessions.count + file.goals.count + file.experiments.count + file.factors.count + file.measurements.count + file.journal.count
            + strength.count + (labs?.drafts.reduce(0) { $0 + $1.newCount } ?? 0)
        tell(count == 1 ? tr("1 entry imported", "1 Eintrag importiert") : tr("\(count) entries imported", "\(count) Einträge importiert"),
             symbol: "square.and.arrow.down.fill") { [weak self] in
            guard let self else { return }
            together(change) {
                undo.forEach { $0() }
                // What was already here keeps its record with start day and ticks, and gets its old words back.
                self.remove(programs: programKeys.filter { key in !oldPrograms.contains { $0.key == key } }, sessions: sessionKeys.filter { key in !oldSessions.contains { $0.key == key } },
                            goals: goalKeys.filter { key in !oldGoals.contains { $0.key == key } }, experiments: experimentKeys.filter { key in !oldExperiments.contains { $0.key == key } },
                            questions: newQuestions.map(\.id))
                oldQuestions.forEach(self.saveFactor)
                hiddenQuestions.forEach { self.setOn(false, factor: $0) }
                oldPrograms.forEach(self.saveProgram)
                oldSessions.forEach(self.saveSession)
                oldGoals.forEach { self.saveGoal($0) }
                oldExperiments.forEach { self.saveExperiment($0, startingOn: nil) }
            }
        }
    }

    private func remove(programs: [String], sessions: [String], goals: [String], experiments: [String], questions: [String]) {
        for record in fetch(#Predicate<ProgramRecord> { programs.contains($0.key) && $0.deletedAt == nil && $0.stateRaw == "library" }) { record.moveToTrash() }
        // The same key can stand for a goal and an experiment.
        for (kind, keys) in [(PlanKind.session, sessions), (PlanKind.goal, goals), (PlanKind.experiment, experiments)] {
            for record in fetch(#Predicate<PlanRecord> { $0.kindRaw == kind && keys.contains($0.key) && $0.deletedAt == nil }) { record.moveToTrash() }
        }
        for record in fetch(#Predicate<JournalFactorRecord> { questions.contains($0.factorID) && $0.deletedAt == nil }) { record.moveToTrash() }
    }
}
