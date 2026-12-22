import Foundation
import SwiftData
import BinisoftKit
import HeraCore

// What the pages for the first start and for importing need from the store.

extension HeraStore {
    /// Everything a new file is compared with, as plain values for the background.
    var importContext: ImportContext {
        ImportContext(known: asFile, factors: factors, answers: answers, notes: notes.mapValues(\.text), modes: notes.compactMapValues(\.choice),
                      parser: LabReportParser(library: labLibrary, person: labPerson, today: DayKey(Date())), reports: labReports, strength: strength)
    }

    /// All own entries in one Hera file: plans, questions, measurements, the journal and lab values.
    var everythingAsFile: HeraFile {
        var file = asFile
        file.journal = JournalFile.entries(answers, notes: notes.mapValues(\.text), modes: notes.compactMapValues(\.choice))
        file.labs = HeraFile.labRows(labReports, library: labLibrary)
        return file
    }

    /// Saves gym sessions without a message. Returns what takes them back.
    func write(_ sessions: [StrengthSession]) -> () -> Void {
        guard !sessions.isEmpty else { return {} }
        let before = Dictionary(strength.map { ($0.id, $0) }) { first, _ in first }
        put(sessions)
        return { [weak self] in
            guard let self else { return }
            let new = Set(sessions.map(\.id)).subtracting(before.keys)
            for row in fetch(nil as Predicate<StrengthRow>?) where new.contains(row.uuid) { context.delete(row) }
            put(sessions.compactMap { before[$0.id] })
        }
    }

    private func put(_ sessions: [StrengthSession]) {
        let rows = Dictionary(fetch(nil as Predicate<StrengthRow>?).map { ($0.uuid, $0) }) { first, _ in first }
        for session in sessions {
            guard let payload = Packed.pack(session) else { continue }
            if let row = rows[session.id] {
                row.day = DayKey(session.start).text
                row.payload = payload
                row.updatedAt = Date()
            } else {
                context.insert(StrengthRow(uuid: session.id, day: DayKey(session.start), payload: payload))
            }
        }
        loadBody()
    }
}
