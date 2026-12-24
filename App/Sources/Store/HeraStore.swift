import CoreData
import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// What a change means for the scores.
struct DataChange: Equatable {
    /// Recalculate from this day on. nil = no score changes.
    var from: DayKey?
    /// Recalculate everything, for example after a new birthday.
    var isFull = false
    /// Patterns between habits and results may look different.
    var touchesPatterns = false
    /// The Health Score stands on it, for example an answer about people or nature.
    var touchesStanding = false

    static let display = DataChange()
    static func scores(from day: DayKey) -> DataChange { DataChange(from: day, touchesPatterns: true) }
    static let patterns = DataChange(touchesPatterns: true)
    /// Goals and programs decide which steps the Health Score suggests.
    static let plans = DataChange(touchesStanding: true)
    static let everything = DataChange(isFull: true, touchesPatterns: true)
    /// The body, blood values or the questionnaire.
    static func body(from day: DayKey) -> DataChange { DataChange(from: day, touchesPatterns: true, touchesStanding: true) }
}

/// Everything the person typed in or imported, as plain values, and the only place that changes it: ordering, timestamps,
/// soft delete, save and Undo live here. Views never write to a model directly.
@MainActor
@Observable
final class HeraStore {
    @ObservationIgnored let context: ModelContext
    @ObservationIgnored let toasts: ToastCenter
    /// Told after every change, also after one that arrived from another device.
    @ObservationIgnored var onChange: ((DataChange) -> Void)?
    @ObservationIgnored let trashPolicy = TrashPolicy(keepDays: 30)
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pendingReload: Task<Void, Never>?
    /// The journal as it was at the first sign of a change from another device. An own change before the reload already loads that
    /// one too, and nobody would hear of it.
    @ObservationIgnored private var beforeRemote: (answers: [JournalAnswer], notes: [DayKey: DayNoteValue], questions: [JournalFactor], choices: [String: FactorChoice])?
    /// False after a save that failed, until one works again.
    @ObservationIgnored private(set) var isSaved = true
    /// True inside `together`: loading and saving wait for its end.
    @ObservationIgnored private(set) var isCollecting = false

    // Journal
    var journal = JournalBook()
    var answers: [JournalAnswer] = []
    var factors = FactorBook()
    var factorChoices: [String: FactorChoice] = [:]
    var notes: [DayKey: DayNoteValue] = [:]
    /// The kind of every day, from the choices in the notes and the journal's answers about being sick.
    var dayModes = DayModes()
    // Plans
    var programs: [StoredProgram] = []
    var goals: [StoredPlan<GoalPlan>] = []
    var experiments: [StoredPlan<ExperimentPlan>] = []
    var sessions: [StoredPlan<ProgramItem>] = []
    /// Finished sessions that belong to no program, newest first.
    var ownSessions: [DoneMark] = []
    // Body, only on this device
    var person: Person
    /// See `setPhoto`.
    var photo: Data?
    var measurements: [BodyMeasurement] = []
    var labReports: [LabReport] = []
    var strength: [StrengthSession] = []
    // Choices that follow the person
    var layout = HomeLayout()

    init(context: ModelContext, toasts: ToastCenter) {
        self.context = context
        self.toasts = toasts
        person = Self.newPerson
        loadPerson()
        reload()
        // Another device's changes arrive in the store without anybody telling this object.
        let remote = NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadSoon() }
        }
        observers = [remote]
    }

    /// Whoever was here before this version keeps the numbers they know.
    private static var newPerson: Person { InstallAge.isNew ? .fresh(on: DayKey(Date())) : Person(startedOn: DayKey(Date())) }

    // MARK: Loading

    func reload() {
        loadJournal()
        loadPlans()
        loadBody()
        loadLayout()
    }

    private func reloadSoon() {
        if beforeRemote == nil { beforeRemote = (answers: answers, notes: notes, questions: factors.custom, choices: factorChoices) }
        pendingReload?.cancel()
        pendingReload = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            // Cancelled: the next one starts from the same state.
            guard !Task.isCancelled, let self, let old = self.beforeRemote else { return }
            self.beforeRemote = nil
            // Own saves send the same notification; only a real difference counts.
            let shown = (self.programs, self.goals, self.experiments, self.sessions, self.ownSessions, self.layout)
            reload()
            if let day = JournalChange.firstDay(old.answers, answers, notes: old.notes, notes) {
                onChange?(.scores(from: day))
            } else if old.questions != factors.custom || old.choices != factorChoices {
                onChange?(.patterns)
            } else if shown != (programs, goals, experiments, sessions, ownSessions, layout) {
                onChange?(.display)
            }
        }
    }

    func fetch<Model: PersistentModel>(_ predicate: Predicate<Model>? = nil, sortBy: [SortDescriptor<Model>] = []) -> [Model] {
        do { return try context.fetch(FetchDescriptor<Model>(predicate: predicate, sortBy: sortBy)) } catch {
            AppLog.error("Reading \(Model.self) failed: \(error.localizedDescription)", category: "store")
            return []
        }
    }

    // MARK: Saving

    func save(_ change: DataChange) {
        guard !isCollecting else { return }
        do {
            try context.save()
            isSaved = true
        } catch {
            isSaved = false
            AppLog.error("Saving failed: \(error.localizedDescription)", category: "store")
            toasts.show(tr("That couldn't be saved", "Das ließ sich nicht speichern"), symbol: "exclamationmark.triangle.fill")
        }
        onChange?(change)
    }

    /// The message after a change that was saved. When saving failed, the warning stays on the screen instead.
    func tell(_ message: String, symbol: String = "checkmark.circle.fill", undo: (() -> Void)? = nil) {
        guard isSaved else { return }
        toasts.show(message, symbol: symbol, undo: undo)
    }

    /// Many changes as one: a file can bring years of entries, and loading and saving after each of them would take minutes.
    func together(_ change: DataChange, _ changes: () -> Void) {
        isCollecting = true
        changes()
        isCollecting = false
        reload()
        save(change)
    }

    /// Things deleted more than 30 days ago go for good. Called once per launch.
    func purgeExpired() {
        func expired<Model: PersistentModel & SoftDeletable>(_ type: Model.Type) -> [Model] {
            fetch(nil as Predicate<Model>?).filter { trashPolicy.isExpired(deletedAt: $0.deletedAt) }
        }
        func purge<Model: PersistentModel & SoftDeletable>(_ type: Model.Type) { expired(type).forEach { context.delete($0) } }
        purge(JournalEntry.self)
        eraseQuestions(expired(JournalFactorRecord.self))
        purge(DayNote.self)
        purge(ProgramRecord.self)
        purge(ProgramMark.self)
        purge(PlanRecord.self)
        purge(SettingRecord.self)
        expired(LabReportRow.self).forEach { context.delete($0) }
        expired(MeasurementRow.self).forEach { context.delete($0) }
        do { try context.save() } catch {
            AppLog.error("Emptying the trash failed: \(error.localizedDescription)", category: "store")
        }
    }

    /// Removes questions for good. Answers to an own one, which nobody could see any more, go with it.
    func eraseQuestions(_ records: [JournalFactorRecord]) {
        for record in records {
            let id = record.factorID
            context.delete(record)
            guard JournalCatalog.factor(id) == nil, fetch(#Predicate<JournalFactorRecord> { $0.factorID == id }).isEmpty else { continue }
            fetch(#Predicate<JournalEntry> { $0.factorID == id }).forEach { context.delete($0) }
        }
    }

    /// Settings → "Delete all my entries". On all devices, because entries sync. False when something is still there.
    func eraseEverything() -> Bool {
        // Its Undo would write to entries that don't exist any more.
        toasts.dismiss()
        var isComplete = true
        func erase<Model: PersistentModel>(_ type: Model.Type) {
            do { try context.delete(model: type) } catch {
                isComplete = false
                AppLog.error("Deleting \(type) failed: \(error.localizedDescription)", category: "store")
            }
        }
        erase(JournalEntry.self)
        erase(JournalFactorRecord.self)
        erase(DayNote.self)
        erase(ProgramRecord.self)
        erase(ProgramMark.self)
        erase(PlanRecord.self)
        erase(SettingRecord.self)
        erase(LabReportRow.self)
        erase(MeasurementRow.self)
        erase(StrengthRow.self)
        erase(ChatRow.self)
        erase(CircleRow.self)
        erase(ProfileRow.self)
        // The rows are gone without a mark, so a Mac has to hear of it.
        do { try context.endLink() } catch {
            isComplete = false
            AppLog.error("Ending the link failed: \(error.localizedDescription)", category: "store")
        }
        person = Self.newPerson
        photo = nil
        reload()
        save(.everything)
        return isComplete && isSaved
    }

    /// What the calculation needs, copied so that it can run in the background.
    func inputs(sources: [String: Date], now: Date = Date()) -> CalculationInputs {
        let modes = dayModes.marked(through: DayKey(now)), checkIns = notes.compactMapValues { $0.checkIn.mean == nil ? nil : $0.checkIn }
        var values: [DayKey: [MetricID: Double]] = [:]
        for item in measurements.sorted(by: { $0.changedAt < $1.changedAt }) { values[item.day, default: [:]][item.metric] = item.value }
        let blood = labHistory.bioAgeValues.map {
            BioBloodValue(marker: $0.markerId, value: $0.canonical, day: $0.day, isBelowLimit: $0.qualifier == .less, isFasting: $0.fasting)
        }
        var inputs = CalculationInputs(person: person, answers: answers, customFactors: factors.custom, modes: modes, checkIns: checkIns, measurements: values,
                                 strength: strength, sources: sources, blood: blood, now: now)
        inputs.goals = goals.filter { !$0.isFinished }.map(\.content)
        inputs.runningPrograms = Set(runningPrograms.map(\.program.key))
        return inputs
    }
}
