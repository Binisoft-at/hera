import BinisoftKitCore
import Foundation
import HeraBase

/// What an import will change, shown before anything is saved. Everything is matched by its stable key,
/// so importing the same file twice changes nothing.
public struct HeraFilePlan {
    /// One thing in a file.
    public enum Record: Equatable, Sendable {
        case program(Program), session(ProgramItem), goal(GoalPlan), experiment(ExperimentPlan), factor(FactorPlan)
        case measurement(MeasurementEntry), journal(PlanJournalEntry), lab(RawRow), unknown(RawRow)

        public var kind: Kind {
            switch self {
            case .program: .program
            case .session: .session
            case .goal: .goal
            case .experiment: .experiment
            case .factor: .factor
            case .measurement: .measurement
            case .journal: .journal
            case .lab: .lab
            case .unknown: .unknown
            }
        }

        public var title: String {
            switch self {
            case .program(let program): program.title
            case .session(let session): session.title
            case .goal(let goal): goal.title.isEmpty ? "\(goal.metric.title): \(goal.goal.text(goal.metric))" : goal.title
            case .experiment(let plan): plan.question
            case .factor(let factor): factor.title
            case .measurement(let entry): "\(entry.metric.title): \(entry.metric.text(entry.value)), \(HeraFormat.day(entry.day, withYear: true))"
            case .journal(let entry): "\(HeraFormat.day(entry.day, withYear: true)): " + [entry.factor, entry.answer?.code ?? "", entry.text].filter { !$0.isEmpty }.joined(separator: ", ")
            case .lab(let row): [row.cells["marker"] ?? "", row.cells["value"] ?? "", row.cells["unit"] ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            case .unknown(let row): ([row.type] + [row.cells["title"] ?? row.cells["key"] ?? ""]).filter { !$0.isEmpty }.joined(separator: ": ")
            }
        }

        fileprivate var key: String {
            let id: String = switch self {
            case .program(let program): program.id
            // The key only: a single session has no versions for different weeks.
            case .session(let session): session.key
            case .goal(let goal): goal.id
            case .experiment(let plan): plan.id
            case .factor(let factor): factor.id
            case .measurement(let entry): entry.id
            case .journal(let entry): entry.id
            case .lab(let row): row.id
            case .unknown(let row): row.id
            }
            return kind.rawValue + "|" + id.lowercased()
        }
    }

    public enum Kind: String, CaseIterable, Sendable {
        case program, session, goal, experiment, factor, measurement, journal, lab, unknown

        public func title(_ count: Int) -> String {
            let one = count == 1
            return switch self {
            case .program: one ? tr("program", "Programm") : tr("programs", "Programme")
            case .session: one ? tr("session", "Einheit") : tr("sessions", "Einheiten")
            case .goal: one ? tr("goal", "Ziel") : tr("goals", "Ziele")
            case .experiment: one ? tr("experiment", "Experiment") : tr("experiments", "Experimente")
            case .factor: one ? tr("journal question", "Tagebuch-Frage") : tr("journal questions", "Tagebuch-Fragen")
            case .measurement: one ? tr("measurement", "Messwert") : tr("measurements", "Messwerte")
            case .journal: one ? tr("journal entry", "Tagebuch-Eintrag") : tr("journal entries", "Tagebuch-Einträge")
            case .lab: one ? tr("lab value", "Laborwert") : tr("lab values", "Laborwerte")
            case .unknown: one ? tr("row for a newer Hera", "Zeile für ein neueres Hera") : tr("rows for a newer Hera", "Zeilen für ein neueres Hera")
            }
        }
    }

    public let plan: ImportPlan<Record>
    private let existing: HeraFile

    public init(_ incoming: HeraFile, existing: HeraFile) {
        self.existing = existing
        plan = ImportPlan(incoming: Self.records(incoming).map { ($0.key, $0) }, existing: Dictionary(Self.records(existing).map { ($0.key, $0) }, uniquingKeysWith: { _, new in new }))
    }

    private static func records(_ file: HeraFile) -> [Record] {
        var result: [Record] = file.programs.map(Record.program) + file.sessions.map(Record.session)
        result += file.factors.map(Record.factor) + file.goals.map(Record.goal) + file.experiments.map(Record.experiment)
        result += file.measurements.map(Record.measurement) + file.journal.map(Record.journal)
        return result + file.labs.map(Record.lab) + file.unknown.map(Record.unknown)
    }

    public var hasChanges: Bool { plan.hasChanges }

    public func entries(_ kind: Kind) -> [ImportPlan<Record>.Entry] { plan.entries.filter { $0.record.kind == kind } }

    /// "1 program, 2 goals new · 1 program updated · 3 unchanged".
    public var summary: String {
        func list(_ action: ImportPlan<Record>.Action) -> String {
            Kind.allCases.compactMap { kind in
                let count = plan.entries.filter { $0.record.kind == kind && $0.action == action }.count
                return count == 0 ? nil : "\(count) \(kind.title(count))"
            }.joined(separator: ", ")
        }
        var parts: [String] = []
        if plan.creates > 0 { parts.append(tr("New: ", "Neu: ") + list(.create)) }
        if plan.updates > 0 { parts.append(tr("Updated: ", "Aktualisiert: ") + list(.update)) }
        if plan.unchanged > 0 { parts.append(tr("Unchanged: ", "Unverändert: ") + "\(plan.unchanged)") }
        return parts.isEmpty ? tr("Nothing to import.", "Nichts zu importieren.") : parts.joined(separator: " · ")
    }

    /// Items an updated program no longer has. A program is replaced as a whole; done marks of these items stay in the history.
    public func removedItems(of program: Program) -> [ProgramItem] {
        guard let old = existing.programs.first(where: { $0.key.lowercased() == program.key.lowercased() }) else { return [] }
        let keys = Set(program.items.map { $0.key.lowercased() })
        return old.items.filter { !keys.contains($0.key.lowercased()) }
    }

    /// The existing content with everything new and changed. Nothing is ever deleted by an import.
    public func merged() -> HeraFile {
        var records: [Record] = [], slots: [String: Int] = [:]
        func put(_ record: Record) {
            if let slot = slots[record.key] { records[slot] = record } else { slots[record.key] = records.count; records.append(record) }
        }
        Self.records(existing).forEach(put)
        plan.entries.filter { $0.action != .unchanged }.map(\.record).forEach(put)
        var file = HeraFile()
        for record in records {
            switch record {
            case .program(let program): file.programs.append(program)
            case .session(let session): file.sessions.append(session)
            case .goal(let goal): file.goals.append(goal)
            case .experiment(let plan): file.experiments.append(plan)
            case .factor(let factor): file.factors.append(factor)
            case .measurement(let entry): file.measurements.append(entry)
            case .journal(let entry): file.journal.append(entry)
            case .lab(let row): file.labs.append(row)
            case .unknown(let row): file.unknown.append(row)
            }
        }
        return file
    }
}
