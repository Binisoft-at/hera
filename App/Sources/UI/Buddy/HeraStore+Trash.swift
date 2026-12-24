import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// Something that was deleted and can still come back.
struct TrashEntry: Identifiable, Equatable {
    enum Kind: Hashable, CaseIterable {
        case program, goal, experiment, session, question, report, measurement, chat
    }

    let id: UUID
    let kind: Kind
    let title: String
    let detail: String
    let deletedAt: Date
    let daysLeft: Int
}

/// The trash for things that are missed: programs, plans, own questions, lab reports and measurements. Single journal answers
/// and ticks stay out, because every correction of an answer leaves an old one behind.
extension HeraStore {
    func trash() -> [TrashEntry] {
        let all = [deletedPrograms(), deletedPlans(), deletedQuestions(), deletedReports(), deletedMeasurements()]
        return all.flatMap { $0 }.sorted { $0.deletedAt > $1.deletedAt }
    }

    private func entry(_ id: UUID, _ kind: TrashEntry.Kind, _ title: String, _ detail: String = "", _ deletedAt: Date?) -> TrashEntry? {
        guard let deletedAt else { return nil }
        return TrashEntry(id: id, kind: kind, title: title, detail: detail, deletedAt: deletedAt, daysLeft: trashPolicy.daysLeft(deletedAt: deletedAt))
    }

    // Something that was imported or typed in again since then would only be there twice, so it isn't offered.

    private func deletedPrograms() -> [TrashEntry] {
        var seen = Set(fetch(#Predicate<ProgramRecord> { $0.deletedAt == nil }).map(\.key))
        return fetch(#Predicate<ProgramRecord> { $0.deletedAt != nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]).compactMap { record in
            guard record.content != nil, seen.insert(record.key).inserted else { return nil }
            return entry(record.uuid, .program, record.title, "", record.deletedAt)
        }
    }

    private func deletedPlans() -> [TrashEntry] {
        var seen = Set(fetch(#Predicate<PlanRecord> { $0.deletedAt == nil }).map { $0.kindRaw + "|" + $0.key })
        return fetch(#Predicate<PlanRecord> { $0.deletedAt != nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]).compactMap { record in
            guard seen.insert(record.kindRaw + "|" + record.key).inserted else { return nil }
            let kind: TrashEntry.Kind = switch record.kindRaw {
            case "experiment": .experiment
            case "session": .session
            default: .goal
            }
            return entry(record.uuid, kind, record.title, "", record.deletedAt)
        }
    }

    private func deletedQuestions() -> [TrashEntry] {
        var seen = Set(fetch(#Predicate<JournalFactorRecord> { $0.deletedAt == nil }).map(\.factorID))
        return fetch(#Predicate<JournalFactorRecord> { $0.deletedAt != nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]).compactMap { record in
            guard let data = record.definition, let factor = try? JSONDecoder().decode(JournalFactor.self, from: data),
                  seen.insert(record.factorID).inserted else { return nil }
            return entry(record.uuid, .question, factor.title.text, "", record.deletedAt)
        }
    }

    private func deletedReports() -> [TrashEntry] {
        fetch(#Predicate<LabReportRow> { $0.deletedAt != nil }).compactMap { row in
            let day = DayKey(row.collectedOn).map { HeraFormat.day($0, withYear: true) } ?? row.collectedOn
            return entry(row.uuid, .report, tr("Lab report from \(day)", "Laborbefund vom \(day)"), row.lab, row.deletedAt)
        }
    }

    private func deletedMeasurements() -> [TrashEntry] {
        var seen = Set(fetch(#Predicate<MeasurementRow> { $0.deletedAt == nil }).map { $0.metric + "|" + $0.day })
        return fetch(#Predicate<MeasurementRow> { $0.deletedAt != nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]).compactMap { row in
            guard let metric = MetricID(rawValue: row.metric), let day = DayKey(row.day), seen.insert(row.metric + "|" + row.day).inserted else { return nil }
            return entry(row.uuid, .measurement, "\(metric.title): \(metric.text(row.value))", HeraFormat.day(day, withYear: true), row.deletedAt)
        }
    }

    // MARK: Back, or gone for good

    func restore(_ entry: TrashEntry) {
        let id = entry.id
        var change = DataChange.display
        switch entry.kind {
        case .program:
            guard let record = fetch(#Predicate<ProgramRecord> { $0.uuid == id }).first else { return }
            marks(deletedWith: record).forEach { $0.restoreFromTrash() }
            record.restoreFromTrash()
        case .goal, .experiment, .session:
            fetch(#Predicate<PlanRecord> { $0.uuid == id }).first?.restoreFromTrash()
        case .question:
            fetch(#Predicate<JournalFactorRecord> { $0.uuid == id }).first?.restoreFromTrash()
            change = .patterns
        case .report:
            fetch(#Predicate<LabReportRow> { $0.uuid == id }).first?.restoreFromTrash()
            change = .scores(from: DayKey(Date()))
        case .measurement:
            guard let row = fetch(#Predicate<MeasurementRow> { $0.uuid == id }).first else { return }
            row.restoreFromTrash()
            change = .scores(from: DayKey(row.day) ?? DayKey(Date()))
        // Chats have a store of their own (see TrashView).
        case .chat: return
        }
        reload()
        save(change)
        tell(tr("“\(entry.title)” is back", "„\(entry.title)“ ist wieder da"), symbol: "arrow.uturn.backward.circle.fill")
    }

    /// Older versions of the same thing are in the trash too, and would show up in its place, so they go with it.
    func deleteForGood(_ entries: [TrashEntry]) {
        // Its Undo would write to something that doesn't exist any more.
        toasts.dismiss()
        for entry in entries {
            let id = entry.id
            switch entry.kind {
            case .program:
                guard let key = fetch(#Predicate<ProgramRecord> { $0.uuid == id }).first?.key else { continue }
                for record in fetch(#Predicate<ProgramRecord> { $0.key == key && $0.deletedAt != nil }) {
                    marks(deletedWith: record).forEach { context.delete($0) }
                    context.delete(record)
                }
            case .goal, .experiment, .session:
                guard let record = fetch(#Predicate<PlanRecord> { $0.uuid == id }).first else { continue }
                let kind = record.kindRaw, key = record.key
                fetch(#Predicate<PlanRecord> { $0.kindRaw == kind && $0.key == key && $0.deletedAt != nil }).forEach { context.delete($0) }
            case .question:
                guard let factorID = fetch(#Predicate<JournalFactorRecord> { $0.uuid == id }).first?.factorID else { continue }
                eraseQuestions(fetch(#Predicate<JournalFactorRecord> { $0.factorID == factorID && $0.deletedAt != nil }))
            case .report:
                fetch(#Predicate<LabReportRow> { $0.uuid == id }).forEach { context.delete($0) }
            case .measurement:
                guard let row = fetch(#Predicate<MeasurementRow> { $0.uuid == id }).first else { continue }
                let metric = row.metric, day = row.day
                fetch(#Predicate<MeasurementRow> { $0.metric == metric && $0.day == day && $0.deletedAt != nil }).forEach { context.delete($0) }
            case .chat: continue
            }
        }
        save(.display)
    }

    /// The ticks that went into the trash together with their program, not the ones that were taken back before.
    private func marks(deletedWith record: ProgramRecord) -> [ProgramMark] {
        guard let deletedAt = record.deletedAt else { return [] }
        let key = record.key
        return fetch(#Predicate<ProgramMark> { $0.programKey == key && $0.deletedAt != nil }).filter { mark in
            mark.deletedAt.map { abs($0.timeIntervalSince(deletedAt)) < 5 } ?? false
        }
    }
}
