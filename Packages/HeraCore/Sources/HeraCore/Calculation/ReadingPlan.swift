import Foundation
import HeraBase

/// How much of Apple Health is in the archive. The past is read from today backwards, so one day says how far that got, and
/// closing the app never loses more than one stretch.
public struct ReadingProgress: Codable, Equatable, Sendable {
    /// Everything from here to today has been read. nil = nothing yet.
    public private(set) var oldest: DayKey?
    /// While a part is read again: where that part begins, and where reading had already got to before.
    private var again: DayKey?
    private var before: DayKey?

    public init(oldest: DayKey? = nil) { self.oldest = oldest }

    /// The days from `day` on are in the archive now.
    public mutating func reached(_ day: DayKey) {
        oldest = day
        guard let again, let before, day <= again else { return }
        oldest = min(day, before)
        self.again = nil
        self.before = nil
    }

    /// Something in the days from `first` on has changed after they were read. `upToDate`: from here on they are known to be right.
    /// Days that were never reached don't matter: their turn comes anyway.
    public mutating func readAgain(from first: DayKey, upToDate day: DayKey) {
        guard let oldest, first < day else { return }
        if let again {
            self.again = min(again, first)
        } else {
            guard oldest < day else { return }
            again = first
            before = oldest
        }
        self.oldest = max(oldest, day)
    }

    /// Whether a day is in the archive, and a change to it has to be read.
    public func hasRead(_ day: DayKey) -> Bool {
        guard let oldest else { return false }
        if day >= oldest { return true }
        guard let again, let before else { return false }
        return day >= before && day < again
    }
}

/// What was added to and deleted from one kind of data since the last look.
public struct HealthChange: Equatable, Sendable {
    /// Days on which the added values begin.
    public var added: Set<DayKey>
    /// Apple Health only says that something was deleted, not from which day.
    public var hasDeletions: Bool

    public init(added: Set<DayKey> = [], hasDeletions: Bool = false) {
        self.added = added
        self.hasDeletions = hasDeletions
    }
}

/// Decides which days have to be read again.
public enum ReadingPlan {
    /// Days that are looked through after something was deleted without a word about the day.
    static let lookBack = 30
    /// More days than this aren't read on the spot but together with the past, which can be interrupted.
    public static let mostAtOnce = 45

    /// Days that changed since they were read. An app that replaces values deletes the old ones and adds new ones on the same days,
    /// so only a deletion on its own needs a look at the last weeks.
    public static func days(_ changes: [HealthChange], today: DayKey) -> Set<DayKey> {
        var days: Set<DayKey> = []
        for change in changes {
            days.formUnion(change.added)
            if change.hasDeletions, change.added.isEmpty { days.formUnion(today.lastDays(lookBack)) }
        }
        return days
    }

    /// The first day from which everything has to be read again because a kind of data shows up that was never there before, or nil.
    /// That happens when the person allows something later. A kind that only begins now has nothing older.
    /// - Parameters:
    ///   - oldest: the oldest day of every kind that has values.
    ///   - seen: kinds that had values before.
    ///   - read: from here on everything has just been read.
    public static func lateKinds(_ oldest: [String: DayKey], seen: Set<String>, read: DayKey) -> DayKey? {
        oldest.filter { !seen.contains($0.key) && $0.value < read }.values.min()
    }
}

public extension Collection where Element == DayKey {
    /// Neighbouring days together, the newest first. Small gaps are filled, because one longer query is cheaper than two.
    func stretches(longest: Int, gap: Int = 2) -> [ClosedRange<DayKey>] {
        var result: [ClosedRange<DayKey>] = []
        for day in Set(self).sorted(by: >) {
            if let last = result.last, last.lowerBound - day <= gap + 1, last.upperBound - day < longest {
                result[result.count - 1] = day...last.upperBound
            } else {
                result.append(day...day)
            }
        }
        return result
    }
}
