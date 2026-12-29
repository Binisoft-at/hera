import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// A program in the library. Built-in ones are only stored once they were started, starred or changed.
struct StoredProgram: Identifiable, Equatable {
    enum State: String { case library, active, paused, finished }

    var program: Program
    var run: ProgramRun?
    var state: State
    var isFavourite = false
    var order = 0.0
    var isBuiltIn = false

    var id: String { program.key }
    var isRunning: Bool { state == .active || state == .paused }
    var active: ActiveProgram? { run.map { ActiveProgram(program: program, run: $0) } }
}

/// A goal, an experiment or an own session.
struct StoredPlan<Content: Codable & Equatable>: Identifiable, Equatable {
    var id: UUID
    var key: String
    var content: Content
    var startDay: DayKey?
    var isFinished: Bool
}

extension HeraStore {
    enum PlanKind { static let goal = "goal", experiment = "experiment", session = "session" }

    func loadPlans() {
        guard !isCollecting else { return }
        var marks: [String: [DoneMark]] = [:]
        for mark in fetch(#Predicate<ProgramMark> { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt)]) {
            guard let data = mark.answers, let done = try? JSONDecoder().decode(DoneMark.self, from: data) else { continue }
            marks[mark.programKey, default: []].append(done)
        }
        ownSessions = (marks[Self.ownSessionsKey] ?? []).filter { $0.state != .skipped }.sorted { ($0.day, $0.at ?? .distantPast) > ($1.day, $1.at ?? .distantPast) }
        var stored: [StoredProgram] = [], seen: Set<String> = []
        let builtIn = Set(BuiltInProgram.allCases.map(\.rawValue))
        let records = fetch(#Predicate<ProgramRecord> { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)])
        let sameKey = Dictionary(grouping: records, by: \.key)
        for record in records {
            let all = sameKey[record.key] ?? []
            guard record === Self.main(all) else { continue }
            seen.insert(record.key)
            guard let data = record.content,
                  let program = try? PlanArchive.decode(Program.self, from: data).content else { continue }
            var run = record.pauses.flatMap { try? JSONDecoder().decode(ProgramRun.self, from: $0) }
            if run == nil, let start = record.startDay.flatMap({ DayKey($0) }) { run = ProgramRun(program: record.key, start: start) }
            for mark in marks[record.key] ?? [] { run?.set(mark) }
            stored.append(StoredProgram(program: program, run: run, state: .init(rawValue: record.stateRaw) ?? .library, isFavourite: all.contains(where: \.isFavourite),
                                        order: record.sortOrder, isBuiltIn: builtIn.contains(record.category)))
        }
        for item in BuiltInProgram.allCases {
            guard let program = item.program(german: HeraLanguage.isGerman), seen.insert(program.key).inserted else { continue }
            stored.append(StoredProgram(program: program, state: .library, order: 1_000 + Double(stored.count), isBuiltIn: true))
        }
        programs = stored.sorted { (a: StoredProgram, b: StoredProgram) -> Bool in
            if a.isFavourite != b.isFavourite { return a.isFavourite }
            if a.order != b.order { return a.order < b.order }
            return a.program.title < b.program.title
        }

        goals = plans(PlanKind.goal)
        experiments = plans(PlanKind.experiment)
        sessions = plans(PlanKind.session)
    }

    private func plans<Content: Codable & Equatable>(_ kind: String) -> [StoredPlan<Content>] {
        let records = fetch(#Predicate<PlanRecord> { $0.kindRaw == kind && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)])
        var seen: Set<String> = [], result: [StoredPlan<Content>] = []
        // The newest version of each, in the order of the list.
        for record in records.filter({ seen.insert($0.key).inserted }).sorted(by: { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }) {
            guard let data = record.content,
                  let content = try? PlanArchive.decode(Content.self, from: data).content else { continue }
            let start: DayKey? = record.startDay.flatMap { DayKey($0) }
            result.append(StoredPlan<Content>(id: record.uuid, key: record.key, content: content, startDay: start, isFinished: record.isFinished))
        }
        return result
    }

    var runningPrograms: [ActiveProgram] { programs.filter(\.isRunning).compactMap(\.active) }

    func program(_ key: String) -> StoredProgram? { programs.first { $0.id == key } }

    // MARK: Programs

    /// Two devices can each have made a record of the same program, for example with a star. The one that was started counts, then the newer one.
    private static func main(_ records: [ProgramRecord]) -> ProgramRecord? { records.first { $0.startDay != nil } ?? records.first }

    private func record(program key: String) -> ProgramRecord? {
        let known = fetch(#Predicate<ProgramRecord> { $0.key == key && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)])
        guard let record = Self.main(known) else { return nil }
        for other in known where other !== record {
            record.isFavourite = record.isFavourite || other.isFavourite
            other.moveToTrash()
        }
        return record
    }

    private func recordOrNew(_ program: Program) -> ProgramRecord {
        if let known = record(program: program.key) { return known }
        let builtIn = BuiltInProgram.allCases.first { $0.program(german: true)?.key == program.key || $0.program(german: false)?.key == program.key }
        let record = ProgramRecord(key: program.key, title: program.title, category: builtIn?.rawValue ?? "", content: try? PlanArchive.encode(program),
                                   sortOrder: Double(programs.count))
        context.insert(record)
        return record
    }

    /// Adds a program to the library or replaces the version with the same key. Progress stays, and so does the plan of the days that are over.
    func saveProgram(_ program: Program) {
        let record = recordOrNew(program)
        if let known = self.program(program.key), var run = known.run, known.program != program {
            run.keep(known.program, before: DayKey(Date()))
            run.marks = []
            record.pauses = try? JSONEncoder().encode(run)
        }
        record.title = program.title
        record.content = try? PlanArchive.encode(program)
        record.touch()
        loadPlans()
        save(.plans)
    }

    func start(_ program: Program, on day: DayKey) {
        let record = recordOrNew(program)
        let before = (record.stateRaw, record.startDay, record.pauses)
        // A second round starts with an empty list of ticks.
        let old = marks(of: program.key)
        old.forEach { $0.moveToTrash() }
        record.stateRaw = StoredProgram.State.active.rawValue
        record.startDay = day.text
        record.pauses = try? JSONEncoder().encode(ProgramRun(program: program.key, start: day))
        record.touch()
        loadPlans()
        save(.plans)
        tell(tr("“\(program.title)” started", "„\(program.title)“ gestartet"), symbol: "flag.fill") { [weak self] in
            (record.stateRaw, record.startDay, record.pauses) = before
            record.touch()
            old.forEach { $0.restoreFromTrash() }
            self?.loadPlans()
            self?.save(.plans)
        }
    }

    /// Changes the run (pause, resume, end, move an item) and keeps everything but the ticks in the program's own record.
    func changeRun(_ key: String, message: String? = nil, symbol: String = "checkmark.circle.fill", _ change: (inout ProgramRun) -> Void) {
        guard let record = record(program: key), var run = program(key)?.run else { return }
        let before = (record.pauses, record.stateRaw)
        change(&run)
        run.marks = []
        record.pauses = try? JSONEncoder().encode(run)
        let isPaused = run.pauses.contains { $0.to == nil }
        record.stateRaw = (run.ended != nil ? StoredProgram.State.finished : isPaused ? .paused : .active).rawValue
        record.touch()
        loadPlans()
        save(.plans)
        guard let message else { return }
        tell(message, symbol: symbol) { [weak self] in
            (record.pauses, record.stateRaw) = before
            record.touch()
            self?.loadPlans()
            self?.save(.plans)
        }
    }

    func setFavourite(_ isFavourite: Bool, program: Program) {
        let record = recordOrNew(program)
        record.isFavourite = isFavourite
        record.touch()
        loadPlans()
        save(.plans)
    }

    func deleteProgram(_ key: String) {
        guard let record = record(program: key) else { return }
        let marks = marks(of: key)
        record.moveToTrash()
        marks.forEach { $0.moveToTrash() }
        loadPlans()
        save(.plans)
        tell(tr("“\(record.title)” deleted", "„\(record.title)“ gelöscht"), symbol: "trash") { [weak self] in
            record.restoreFromTrash()
            marks.forEach { $0.restoreFromTrash() }
            self?.loadPlans()
            self?.save(.plans)
        }
    }

    // MARK: Ticks

    private func marks(of key: String) -> [ProgramMark] { fetch(#Predicate<ProgramMark> { $0.programKey == key && $0.deletedAt == nil }) }

    /// Saves what happened with an item; nil takes it back.
    func mark(_ item: PlannedItem, _ mark: DoneMark?) {
        let key = item.program, name = item.item.key, day = item.day.text, slot = item.slot
        let sameDay: [ProgramMark] = fetch(#Predicate<ProgramMark> { $0.programKey == key && $0.day == day && $0.deletedAt == nil })
        let known = sameDay.filter { row in
            guard row.itemKey == name, let data = row.answers else { return false }
            return (try? JSONDecoder().decode(DoneMark.self, from: data))?.slot == slot
        }
        known.forEach { $0.moveToTrash() }
        if let mark {
            let row = ProgramMark(programKey: key, itemKey: name, day: item.day, state: mark.state.rawValue, value: mark.value)
            row.answers = try? JSONEncoder().encode(mark)
            context.insert(row)
        }
        loadPlans()
        save(.plans)
    }

    func toggle(_ item: PlannedItem) {
        mark(item, item.state == .done ? nil : item.ticked(at: Date()))
    }

    // MARK: Goals, experiments, own sessions

    private func plan(_ kind: String, _ key: String) -> PlanRecord? {
        // In two steps, because in one the compiler needs too long for it on a slow Mac.
        let same = #Predicate<PlanRecord> { $0.kindRaw == kind && $0.key == key && $0.deletedAt == nil }
        let known = fetch(same, sortBy: [SortDescriptor(\PlanRecord.modifiedAt, order: .reverse)])
        known.dropFirst().forEach { $0.moveToTrash() }
        return known.first
    }

    private func savePlan(_ kind: String, key: String, title: String, content: Data?, startDay: DayKey?) {
        if let known = plan(kind, key) {
            known.title = title
            known.content = content
            known.startDay = startDay?.text ?? known.startDay
            known.touch()
        } else {
            let record = PlanRecord(key: key, kind: kind, title: title, content: content, startDay: startDay)
            record.sortOrder = Double(goals.count + experiments.count + sessions.count)
            context.insert(record)
        }
        loadPlans()
        save(.plans)
    }

    func saveGoal(_ goal: GoalPlan, startingOn day: DayKey = DayKey(Date())) {
        // Goals are in iCloud, and the value at the start can come from Apple Health. The history has it whenever it is needed.
        var goal = goal
        goal.from = nil
        savePlan(PlanKind.goal, key: goal.key, title: goal.title, content: try? PlanArchive.encode(goal), startDay: plan(PlanKind.goal, goal.key) == nil ? day : nil)
    }

    func saveExperiment(_ experiment: ExperimentPlan, startingOn day: DayKey?) {
        savePlan(PlanKind.experiment, key: experiment.key, title: experiment.question, content: try? PlanArchive.encode(experiment), startDay: day)
    }

    func saveSession(_ item: ProgramItem) {
        savePlan(PlanKind.session, key: item.key, title: item.title, content: try? PlanArchive.encode(item), startDay: nil)
    }

    func setFinished(_ isFinished: Bool, plan id: UUID, showsMessage: Bool = true) {
        guard let record = fetch(#Predicate<PlanRecord> { $0.uuid == id }).first else { return }
        record.isFinished = isFinished
        record.touch()
        loadPlans()
        save(.plans)
        guard showsMessage else { return }
        tell(isFinished ? tr("Marked as finished", "Als erledigt markiert") : tr("Active again", "Wieder aktiv"),
                    symbol: isFinished ? "checkmark.circle.fill" : "arrow.uturn.backward") { [weak self] in
            record.isFinished = !isFinished
            record.touch()
            self?.loadPlans()
            self?.save(.plans)
        }
    }

    func deletePlan(_ id: UUID) {
        guard let found = fetch(#Predicate<PlanRecord> { $0.uuid == id }).first, let record = plan(found.kindRaw, found.key) else { return }
        record.moveToTrash()
        loadPlans()
        save(.plans)
        tell(tr("“\(record.title)” deleted", "„\(record.title)“ gelöscht"), symbol: "trash") { [weak self] in
            record.restoreFromTrash()
            self?.loadPlans()
            self?.save(.plans)
        }
    }
}
