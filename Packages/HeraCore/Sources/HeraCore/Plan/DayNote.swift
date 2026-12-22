import Foundation
import HeraBase
import HeraJournal
import HeraReadiness

/// Morning check-in, kind of day and the words about it.
public struct DayNoteValue: Equatable, Sendable {
    public var checkIn: CheckIn
    public var mode: DayMode
    public var text: String
    public var changedAt: Date

    public init(checkIn: CheckIn = CheckIn(), mode: DayMode = .normal, text: String = "", changedAt: Date = .distantPast) {
        self.checkIn = checkIn
        self.mode = mode
        self.text = text
        self.changedAt = changedAt
    }

    /// Two devices can each have started a note for the same day. The newer answer counts, and what only one of them knows stays.
    public func merged(with other: DayNoteValue) -> DayNoteValue {
        let (new, old) = changedAt >= other.changedAt ? (self, other) : (other, self)
        var result = new
        for item in CheckIn.Item.allCases { result.checkIn[item] = new.checkIn[item] ?? old.checkIn[item] }
        if new.mode == .normal { result.mode = old.mode }
        if new.text.isEmpty { result.text = old.text } else if !old.text.isEmpty, !new.text.contains(old.text) {
            result.text = old.text.contains(new.text) ? old.text : old.text + "\n" + new.text
        }
        return result
    }
}

/// What another device has changed, told from the loaded entries before and after.
public enum JournalChange {
    /// The first day on which an answer, a note or the kind of day differs. nil when nothing does.
    public static func firstDay(_ old: [JournalAnswer], _ new: [JournalAnswer], notes oldNotes: [DayKey: DayNoteValue], _ newNotes: [DayKey: DayNoteValue]) -> DayKey? {
        let answers = Set(old).symmetricDifference(new).map(\.day)
        let notes = Set(oldNotes.keys).union(newNotes.keys).filter { oldNotes[$0] != newNotes[$0] }
        return (answers + notes).min()
    }
}
