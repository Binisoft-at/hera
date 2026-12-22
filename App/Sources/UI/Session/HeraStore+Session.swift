import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// Finished sessions. The ones from a running program are ticks in its plan; own ones and those from the library are kept under a name of their own.
extension HeraStore {
    static let ownSessionsKey = "own-sessions"

    /// Everything that was finished of this session, newest first.
    func finishedSessions(_ item: ProgramItem, program: String?) -> [DoneMark] {
        let key = program ?? Self.ownSessionsKey, name = item.key
        let rows = fetch(#Predicate<ProgramMark> { $0.programKey == key && $0.itemKey == name && $0.deletedAt == nil })
        return rows.compactMap { row in row.answers.flatMap { try? JSONDecoder().decode(DoneMark.self, from: $0) } }
            .filter { $0.state != .skipped }
            .sorted { ($0.day, $0.at ?? .distantPast) > ($1.day, $1.at ?? .distantPast) }
    }

    /// Saves an own session. The same `slot` again replaces the entry, for example when "partly" becomes "done".
    func saveOwnSession(_ mark: DoneMark) {
        let key = Self.ownSessionsKey, name = mark.item, day = mark.day.text
        for row in fetch(#Predicate<ProgramMark> { $0.programKey == key && $0.itemKey == name && $0.day == day && $0.deletedAt == nil }) {
            guard let known = row.answers.flatMap({ try? JSONDecoder().decode(DoneMark.self, from: $0) }), known.slot == mark.slot else { continue }
            row.moveToTrash()
        }
        let row = ProgramMark(programKey: key, itemKey: name, day: mark.day, state: mark.state.rawValue, value: mark.value)
        row.answers = try? JSONEncoder().encode(mark)
        context.insert(row)
        loadPlans()
        save(.display)
    }

    /// An own session or one from any program in the library.
    func sessionItem(_ key: String) -> ProgramItem? {
        if let own = sessions.first(where: { $0.content.key == key }) { return own.content }
        for stored in programs {
            if let item = stored.program.items.first(where: { $0.key == key && $0.kind == .session }) { return item }
        }
        return nil
    }

    func deleteOwnSession(_ mark: DoneMark) {
        let key = Self.ownSessionsKey, name = mark.item, day = mark.day.text
        let rows = fetch(#Predicate<ProgramMark> { $0.programKey == key && $0.itemKey == name && $0.day == day && $0.deletedAt == nil })
        guard let row = rows.first(where: { row in row.answers.flatMap { try? JSONDecoder().decode(DoneMark.self, from: $0) }?.slot == mark.slot }) else { return }
        row.moveToTrash()
        loadPlans()
        save(.display)
        toasts.show(tr("Entry deleted", "Eintrag gelöscht"), symbol: "trash") { [weak self] in
            row.restoreFromTrash()
            self?.loadPlans()
            self?.save(.display)
        }
    }
}
