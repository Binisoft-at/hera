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
        guard let row = fetch(nil as Predicate<ProfileRow>?).first else { return }
        photo = row.photo
        if let known = Packed.unpack(row.payload, as: Person.self) { person = known }
    }

    /// Changes the profile, the questionnaire or a setting that belongs to the body. Scores follow by themselves.
    func updatePerson(_ change: (inout Person) -> Void) {
        var next = person
        change(&next)
        guard next != person else { return }
        let before = person
        write(next)
        // Only a name: no number moves.
        var named = before
        named.name = next.name
        guard named != next else { save(.display); return }
        var kind = DataChange.scores(from: DayKey(Date()))
        if next.changesHistory(from: before) {
            // Weight and VO₂max move a little every day; they don't rewrite the past.
            var steady = next.profile
            steady.weightKg = before.profile.weightKg
            steady.vo2Max = before.profile.vo2Max
            var comparable = next
            comparable.profile = steady
            kind = comparable.changesHistory(from: before) ? .everything : .scores(from: DayKey(Date()) - 1)
        }
        kind.touchesStanding = next.profile != before.profile || next.answers != before.answers || next.health != before.health
        save(kind)
    }

    private func write(_ next: Person) {
        person = next
        let payload = Packed.pack(next) ?? Data()
        if let row = fetch(nil as Predicate<ProfileRow>?).first {
            row.payload = payload
            row.updatedAt = Date()
        } else {
            context.insert(ProfileRow(payload: payload))
        }
    }

    /// Any picture, kept as a small square one. nil takes it away. Its row keeps its date, because the picture doesn't travel to the Mac.
    func setPhoto(_ picture: Data?) {
        let data = picture.flatMap(ProfilePicture.square)
        guard picture == nil || data != nil else {
            toasts.show(tr("I can't open that photo", "Das Foto lässt sich nicht öffnen"), symbol: "exclamationmark.triangle.fill")
            return
        }
        if let row = fetch(nil as Predicate<ProfileRow>?).first {
            row.photo = data
        } else if let data {
            let row = ProfileRow(payload: Packed.pack(person) ?? Data())
            row.photo = data
            context.insert(row)
        }
        photo = data
        save(.display)
    }

    /// The times of a night, entered by hand. nil takes them away. Later nights look back at it, so everything from that day on follows.
    func setSleepNote(_ note: SleepNote?, on day: DayKey) {
        let before = person.sleepNotes[day.text]
        guard note != before else { return }
        put(note, on: day)
        tell(note == nil ? tr("Your times are removed", "Deine Zeiten sind entfernt") : tr("Night saved", "Nacht gespeichert"), symbol: "bed.double.fill") { [weak self] in
            self?.put(before, on: day)
        }
    }

    private func put(_ note: SleepNote?, on day: DayKey) {
        var next = person
        next.sleepNotes[day.text] = note
        write(next)
        save(.scores(from: day))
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
        save(.body(from: day))
        guard message else { return }
        tell(tr("\(metric.title) saved", "\(metric.title) gespeichert"), symbol: metric.symbol) { [weak self] in
            undo()
            self?.save(.body(from: day))
        }
    }

    func deleteMeasurement(_ id: UUID) {
        guard let row = fetch(#Predicate<MeasurementRow> { $0.uuid == id }).first, let day = DayKey(row.day) else { return }
        row.moveToTrash()
        loadBody()
        save(.body(from: day))
        tell(tr("Entry deleted", "Eintrag gelöscht"), symbol: "trash") { [weak self] in
            row.restoreFromTrash()
            self?.loadBody()
            self?.save(.body(from: day))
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
        save(.body(from: DayKey(Date())))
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
        save(.body(from: DayKey(Date())))
        tell(tr("Report deleted", "Befund gelöscht"), symbol: "trash") { [weak self] in
            row.restoreFromTrash()
            self?.loadBody()
            self?.save(.body(from: DayKey(Date())))
        }
    }
}
