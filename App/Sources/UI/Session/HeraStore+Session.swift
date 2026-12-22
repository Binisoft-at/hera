import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// Finished sessions. The ones from a running program are ticks in its plan; own ones and those from the library are kept under a name of their own.
extension HeraStore {
    private static let ownSessions = "own-sessions"

    /// Everything that was finished of this session, newest first.
    func finishedSessions(_ item: ProgramItem, program: String?) -> [DoneMark] {
        let key = program ?? Self.ownSessions, name = item.key
        let rows = fetch(#Predicate<ProgramMark> { $0.programKey == key && $0.itemKey == name && $0.deletedAt == nil })
        return rows.compactMap { row in row.answers.flatMap { try? JSONDecoder().decode(DoneMark.self, from: $0) } }
            .filter { $0.state != .skipped }
            .sorted { ($0.day, $0.at ?? .distantPast) > ($1.day, $1.at ?? .distantPast) }
    }

    /// Saves an own session. The same `slot` again replaces the entry, for example when "partly" becomes "done".
    func saveOwnSession(_ mark: DoneMark) {
        let key = Self.ownSessions, name = mark.item, day = mark.day.text
        for row in fetch(#Predicate<ProgramMark> { $0.programKey == key && $0.itemKey == name && $0.day == day && $0.deletedAt == nil }) {
            guard let known = row.answers.flatMap({ try? JSONDecoder().decode(DoneMark.self, from: $0) }), known.slot == mark.slot else { continue }
            row.moveToTrash()
        }
        let row = ProgramMark(programKey: key, itemKey: name, day: mark.day, state: mark.state.rawValue, value: mark.value)
        row.answers = try? JSONEncoder().encode(mark)
        context.insert(row)
        save(.display)
    }
}
