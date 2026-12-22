import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// A value the person typed in or imported.
struct BodyMeasurement: Identifiable, Equatable {
    var id: UUID
    var metric: MetricID
    var day: DayKey
    var value: Double
    var changedAt: Date
}

extension HeraStore {
    // MARK: The person

    func loadPerson() {
        guard let row = fetch(nil as Predicate<ProfileRow>?).first, let known = Packed.unpack(row.payload, as: Person.self) else { return }
        person = known
    }

    /// Changes the profile, the questionnaire or a setting that belongs to the body. Scores follow by themselves.
    func updatePerson(_ change: (inout Person) -> Void) {
        var next = person
        change(&next)
        guard next != person else { return }
        let before = person
        person = next
        let payload = Packed.pack(next) ?? Data()
        if let row = fetch(nil as Predicate<ProfileRow>?).first {
            row.payload = payload
            row.updatedAt = Date()
        } else {
            context.insert(ProfileRow(payload: payload))
        }
        if next.changesHistory(from: before) {
            // Weight and VO₂max move a little every day; they don't rewrite the past.
            var steady = next.profile
            steady.weightKg = before.profile.weightKg
            steady.vo2Max = before.profile.vo2Max
            var comparable = next
            comparable.profile = steady
            save(comparable.changesHistory(from: before) ? .everything : .scores(from: DayKey(Date()) - 1))
        } else {
            save(.scores(from: DayKey(Date())))
        }
    }

    // MARK: Measurements

    func loadBody() {
        guard !isCollecting else { return }
        measurements = fetch(#Predicate<MeasurementRow> { $0.deletedAt == nil }).compactMap { row in
            guard let metric = MetricID(rawValue: row.metric), let day = DayKey(row.day) else { return nil }
            return BodyMeasurement(id: row.uuid, metric: metric, day: day, value: row.value, changedAt: row.modifiedAt)
        }.sorted { ($0.day, $0.changedAt) > ($1.day, $1.changedAt) }
        labReports = fetch(#Predicate<LabReportRow> { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.collectedOn, order: .reverse)])
            .compactMap { Packed.unpack($0.payload) }
        strength = fetch(nil as Predicate<StrengthRow>?, sortBy: [SortDescriptor(\.day)]).compactMap { Packed.unpack($0.payload) }
    }

    /// One value per metric and day; the newest entry counts.
    func addMeasurement(_ metric: MetricID, _ value: Double, on day: DayKey, message: Bool = true) {
        let undo = write([MeasurementEntry(metric: metric, day: day, value: value)])
        save(.scores(from: day))
        guard message else { return }
        tell(tr("\(metric.title) saved", "\(metric.title) gespeichert"), symbol: metric.symbol) { [weak self] in
            undo()
            self?.save(.scores(from: day))
        }
    }

    func deleteMeasurement(_ id: UUID) {
        guard let row = fetch(#Predicate<MeasurementRow> { $0.uuid == id }).first, let day = DayKey(row.day) else { return }
        row.moveToTrash()
        loadBody()
        save(.scores(from: day))
        tell(tr("Entry deleted", "Eintrag gelöscht"), symbol: "trash") { [weak self] in
            row.restoreFromTrash()
            self?.loadBody()
            self?.save(.scores(from: day))
        }
    }

    func write(_ entries: [MeasurementEntry]) -> () -> Void {
        guard !entries.isEmpty else { return {} }
        var known = Dictionary(grouping: fetch(#Predicate<MeasurementRow> { $0.deletedAt == nil })) { $0.metric + "|" + $0.day }
        var added: [MeasurementRow] = [], replaced: [MeasurementRow] = []
        for entry in entries where entry.value.isFinite {
            let key = entry.metric.rawValue + "|" + entry.day.text
            let old = known[key] ?? []
            old.forEach { $0.moveToTrash() }
            replaced += old
            let row = MeasurementRow(metric: entry.metric, day: entry.day, value: entry.value)
            context.insert(row)
            added.append(row)
            known[key] = [row]
        }
        loadBody()
        return { [weak self] in
            // In this order: a day that is in the file twice has replaced its own first value.
            replaced.forEach { $0.restoreFromTrash() }
            added.forEach { $0.moveToTrash() }
            self?.loadBody()
        }
    }

    // MARK: Lab reports

    var labPerson: LabPerson { person.labPerson }

    /// The biomarker library with the names this person's laboratories use.
    var labLibrary: LabLibrary { person.labNames.isEmpty ? .shared : LabLibrary.shared.adding(personalNames: person.labNames) }

    var labHistory: LabHistory { LabHistory(reports: labReports, engine: LabStatusEngine(library: labLibrary, person: labPerson)) }

    func saveReport(_ report: LabReport) {
        put(report)
        loadBody()
        save(.scores(from: DayKey(Date())))
    }

    /// Writes several reports without a message of its own. Returns what takes them back.
    func write(_ reports: [LabReport]) -> () -> Void {
        guard !reports.isEmpty else { return {} }
        let ids = Set(reports.map(\.id)), before = labReports.filter { ids.contains($0.id) }, known = Set(before.map(\.id))
        reports.forEach(put)
        loadBody()
        return { [weak self] in
            guard let self else { return }
            before.forEach(put)
            for id in ids.subtracting(known) { fetch(#Predicate<LabReportRow> { $0.uuid == id }).first?.moveToTrash() }
            loadBody()
        }
    }

    private func put(_ report: LabReport) {
        let id = report.id
        guard let payload = Packed.pack(report) else { return }
        if let row = fetch(#Predicate<LabReportRow> { $0.uuid == id }).first {
            row.payload = payload
            row.collectedOn = report.day.text
            row.lab = report.lab ?? ""
            row.deletedAt = nil
            row.touch()
        } else {
            context.insert(LabReportRow(uuid: id, collectedOn: report.day, lab: report.lab ?? "", payload: payload))
        }
    }

    func deleteReport(_ id: UUID) {
        guard let row = fetch(#Predicate<LabReportRow> { $0.uuid == id }).first else { return }
        row.moveToTrash()
        loadBody()
        save(.scores(from: DayKey(Date())))
        tell(tr("Report deleted", "Befund gelöscht"), symbol: "trash") { [weak self] in
            row.restoreFromTrash()
            self?.loadBody()
            self?.save(.scores(from: DayKey(Date())))
        }
    }

    // MARK: Gym sessions from George

    /// Replaces sessions with the same id. Returns the oldest day that changed.
    @discardableResult
    func saveStrength(_ sessions: [StrengthSession]) -> DayKey? {
        for session in sessions {
            let id = session.id
            guard let payload = Packed.pack(session) else { continue }
            if let row = fetch(#Predicate<StrengthRow> { $0.uuid == id }).first {
                row.payload = payload
            } else {
                context.insert(StrengthRow(uuid: id, day: DayKey(session.start), payload: payload))
            }
        }
        loadBody()
        guard let first = sessions.map({ DayKey($0.start) }).min() else { return nil }
        save(.scores(from: first))
        return first
    }
}
