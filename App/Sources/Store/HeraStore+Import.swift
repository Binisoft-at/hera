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

    /// Takes over a checked file. One Undo takes everything back.
    func apply(_ file: HeraFile) {
        let programKeys = file.programs.map(\.key), sessionKeys = file.sessions.map(\.key), goalKeys = file.goals.map(\.key), experimentKeys = file.experiments.map(\.key)
        let oldPrograms = programs.filter { programKeys.contains($0.id) && (!$0.isBuiltIn || $0.isRunning) }.map(\.program)
        let oldSessions = sessions.filter { sessionKeys.contains($0.key) }.map(\.content)
        let oldGoals = goals.filter { goalKeys.contains($0.key) }.map(\.content)
        let oldExperiments = experiments.filter { experimentKeys.contains($0.key) }.map(\.content)
        let newFactors = file.factors.map(\.journalFactor).filter { factors[$0.id] == nil }

        file.factors.map(\.journalFactor).forEach(saveFactor)
        file.programs.forEach(saveProgram)
        file.sessions.forEach(saveSession)
        file.goals.forEach { saveGoal($0) }
        file.experiments.forEach { saveExperiment($0, startingOn: nil) }
        let undoMeasurements = write(file.measurements)
        let labs = file.labImport(parser: LabReportParser(library: labLibrary, person: labPerson, today: DayKey(Date())), existing: labReports)
        let known = Dictionary(labReports.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let undoLabs = write(labs?.apply(to: labReports).filter { known[$0.id] != $0 } ?? [])
        let now = Date()
        var imported: [JournalAnswer] = [], texts: [(DayKey, String)] = []
        for entry in file.journal {
            if let factor = factors.factor(named: entry.factor), let value = entry.answer?.value(for: factor) {
                imported.append(JournalAnswer(day: entry.day, factorID: factor.id, value: value, source: .imported, changedAt: now))
            }
            if entry.factor.isEmpty, !entry.text.isEmpty { texts.append((entry.day, entry.text)) }
        }
        let undoAnswers = write(imported)
        let oldTexts = texts.map { ($0.0, notes[$0.0]?.text ?? "") }
        for (day, text) in texts {
            let known = notes[day]?.text ?? ""
            if !known.contains(text) { setText(known.isEmpty ? text : known + "\n" + text, on: day) }
        }
        let first = (file.measurements.map(\.day) + imported.map(\.day) + (labs == nil ? [] : [DayKey(Date())])).min()
        save(first.map { .scores(from: $0) } ?? .patterns)

        let count = file.programs.count + file.sessions.count + file.goals.count + file.experiments.count + file.factors.count + file.measurements.count + file.journal.count
            + (labs.map { file.labs.count - $0.skipped.count } ?? 0)
        toasts.show(count == 1 ? tr("1 entry imported", "1 Eintrag importiert") : tr("\(count) entries imported", "\(count) Einträge importiert"),
                    symbol: "square.and.arrow.down.fill") { [weak self] in
            guard let self else { return }
            undoAnswers()
            undoMeasurements()
            undoLabs()
            for (day, text) in oldTexts { setText(text, on: day) }
            remove(programs: programKeys, sessions: sessionKeys, goals: goalKeys, experiments: experimentKeys, factors: newFactors.map(\.id))
            oldPrograms.forEach(saveProgram)
            oldSessions.forEach(saveSession)
            oldGoals.forEach { self.saveGoal($0) }
            oldExperiments.forEach { self.saveExperiment($0, startingOn: nil) }
            save(first.map { .scores(from: $0) } ?? .patterns)
        }
    }

    private func remove(programs: [String], sessions: [String], goals: [String], experiments: [String], factors: [String]) {
        for record in fetch(#Predicate<ProgramRecord> { programs.contains($0.key) && $0.deletedAt == nil && $0.stateRaw == "library" }) { record.moveToTrash() }
        let keys = sessions + goals + experiments
        for record in fetch(#Predicate<PlanRecord> { keys.contains($0.key) && $0.deletedAt == nil }) { record.moveToTrash() }
        for record in fetch(#Predicate<JournalFactorRecord> { factors.contains($0.factorID) && $0.deletedAt == nil }) { record.moveToTrash() }
        loadJournal()
        loadPlans()
    }
}

private extension FactorPlan {
    /// An own question in the words of the file format, to compare it with a new file.
    init(_ factor: JournalFactor) {
        let key = factor.id.hasPrefix("custom.") ? String(factor.id.dropFirst(7)) : factor.id
        let isNight = factor.slot == .nighttime
        switch factor.answer {
        case .yesNo, .time: self.init(key: key, title: factor.title.text, text: factor.note?.text ?? "", kind: .toggle, isNight: isNight)
        case .amount(let unit, _, _, let maximum, _):
            self.init(key: key, title: factor.title.text, text: factor.note?.text ?? "", kind: .number, unit: unit.plural.text, high: maximum, isNight: isNight)
        case .scale(let low, let high):
            self.init(key: key, title: factor.title.text, text: factor.note?.text ?? "", kind: .scale, low: Double(low), high: Double(high), isNight: isNight)
        }
    }
}
