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

    static let display = DataChange()
    static func scores(from day: DayKey) -> DataChange { DataChange(from: day, touchesPatterns: true) }
    static let patterns = DataChange(touchesPatterns: true)
    static let everything = DataChange(isFull: true, touchesPatterns: true)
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
    @ObservationIgnored private var fingerprint = ""

    // Journal
    internal(set) var journal = JournalBook()
    internal(set) var answers: [JournalAnswer] = []
    internal(set) var factors = FactorBook()
    internal(set) var factorChoices: [String: FactorChoice] = [:]
    internal(set) var notes: [DayKey: DayNoteValue] = [:]
    // Plans
    internal(set) var programs: [StoredProgram] = []
    internal(set) var goals: [StoredPlan<GoalPlan>] = []
    internal(set) var experiments: [StoredPlan<ExperimentPlan>] = []
    internal(set) var sessions: [StoredPlan<ProgramItem>] = []
    // Body, only on this device
    internal(set) var person: Person
    internal(set) var measurements: [BodyMeasurement] = []
    internal(set) var labReports: [LabReport] = []
    internal(set) var strength: [StrengthSession] = []
    // Choices that follow the person
    internal(set) var layout = HomeLayout()

    init(context: ModelContext, toasts: ToastCenter) {
        self.context = context
        self.toasts = toasts
        person = Person(startedOn: DayKey(Date()))
        loadPerson()
        reload()
        fingerprint = makeFingerprint()
        // Another device's changes arrive in the store without anybody telling this object.
        let remote = NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadSoon() }
        }
        observers = [remote]
    }

    // MARK: Loading

    func reload() {
        loadJournal()
        loadPlans()
        loadBody()
        loadLayout()
    }

    private func reloadSoon() {
        pendingReload?.cancel()
        pendingReload = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            // Own saves send the same notification; only a real difference counts.
            let before = fingerprint
            reload()
            fingerprint = makeFingerprint()
            guard before != fingerprint else { return }
            let oldest = DayKey(Date()) - 30
            onChange?(.scores(from: oldest))
        }
    }

    /// Changes when any answer, note or plan changed.
    private func makeFingerprint() -> String {
        let latest = answers.map(\.changedAt).max()?.timeIntervalSince1970 ?? 0
        let noted = notes.values.map(\.changedAt).max()?.timeIntervalSince1970 ?? 0
        let marks = programs.reduce(0) { $0 + ($1.run?.marks.count ?? 0) }
        return "\(answers.count)|\(latest)|\(notes.count)|\(noted)|\(programs.count)|\(marks)|\(goals.count)|\(experiments.count)|\(sessions.count)"
    }

    func fetch<Model: PersistentModel>(_ predicate: Predicate<Model>? = nil, sortBy: [SortDescriptor<Model>] = []) -> [Model] {
        do { return try context.fetch(FetchDescriptor<Model>(predicate: predicate, sortBy: sortBy)) } catch {
            AppLog.error("Reading \(Model.self) failed: \(error.localizedDescription)", category: "store")
            return []
        }
    }

    // MARK: Saving

    func save(_ change: DataChange) {
        do {
            try context.save()
        } catch {
            AppLog.error("Saving failed: \(error.localizedDescription)", category: "store")
            toasts.show(tr("That couldn't be saved", "Das ließ sich nicht speichern"), symbol: "exclamationmark.triangle.fill")
        }
        fingerprint = makeFingerprint()
        onChange?(change)
    }

    /// Things deleted more than 30 days ago go for good. Called once per launch.
    func purgeExpired() {
        func purge<Model: PersistentModel & SoftDeletable>(_ type: Model.Type) {
            for model in fetch(nil as Predicate<Model>?) where trashPolicy.isExpired(deletedAt: model.deletedAt) { context.delete(model) }
        }
        purge(JournalEntry.self)
        purge(JournalFactorRecord.self)
        purge(DayNote.self)
        purge(ProgramRecord.self)
        purge(ProgramMark.self)
        purge(PlanRecord.self)
        purge(SettingRecord.self)
        purge(LabReportRow.self)
        purge(MeasurementRow.self)
        try? context.save()
    }

    /// Settings → "Delete all my entries". On all devices, because entries sync.
    func eraseEverything() {
        do {
            try context.delete(model: JournalEntry.self)
            try context.delete(model: JournalFactorRecord.self)
            try context.delete(model: DayNote.self)
            try context.delete(model: ProgramRecord.self)
            try context.delete(model: ProgramMark.self)
            try context.delete(model: PlanRecord.self)
            try context.delete(model: SettingRecord.self)
            try context.delete(model: LabReportRow.self)
            try context.delete(model: MeasurementRow.self)
            try context.delete(model: StrengthRow.self)
            try context.delete(model: ChatRow.self)
            try context.delete(model: ProfileRow.self)
        } catch {
            AppLog.error("Deleting everything failed: \(error.localizedDescription)", category: "store")
        }
        person = Person(startedOn: DayKey(Date()))
        reload()
        save(.everything)
    }

    /// What the calculation needs, copied so that it can run in the background.
    func inputs(sources: [String: Date], now: Date = Date()) -> CalculationInputs {
        var modes: [DayKey: DayMode] = [:], checkIns: [DayKey: CheckIn] = [:]
        for (day, note) in notes {
            if note.mode != .normal { modes[day] = note.mode }
            if note.checkIn.mean != nil { checkIns[day] = note.checkIn }
        }
        for answer in answers where answer.factorID == JournalCatalog.sickID && answer.value == .yes && modes[answer.day] == nil {
            modes[answer.day] = .sick
        }
        var values: [DayKey: [MetricID: Double]] = [:]
        for item in measurements.sorted(by: { $0.changedAt < $1.changedAt }) { values[item.day, default: [:]][item.metric] = item.value }
        let blood = labHistory.bioAgeValues.map {
            BioBloodValue(marker: $0.markerId, value: $0.canonical, day: $0.day, isBelowLimit: $0.qualifier == .less, isFasting: $0.fasting)
        }
        return CalculationInputs(person: person, answers: answers, customFactors: factors.custom, modes: modes, checkIns: checkIns, measurements: values,
                                 strength: strength, sources: sources, blood: blood, now: now)
    }
}
