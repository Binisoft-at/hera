import Foundation
import HeraBase
import HeraPrograms

/// One week of a program the way people look at it: what is there every day, and what only on some days.
public struct ProgramWeekPlan: Identifiable, Sendable {
    public struct Day: Identifiable, Sendable {
        public var day: DayKey
        /// Without the items that are there every day.
        public var items: [PlannedItem]
        /// Rules that only have something to say that day.
        public var notes: [ProgramDay.Note]
        public var id: DayKey { day }
    }

    /// 1 = the first week.
    public var number: Int
    public var first: DayKey
    public var last: DayKey
    public var phase: ProgramPhase?
    public var week: ProgramWeek?
    /// As planned today in the running week, otherwise on the first day that has it.
    public var everyDay: [PlannedItem]
    public var days: [Day]

    public var id: Int { number }
    public var isEmpty: Bool { everyDay.isEmpty && days.allSatisfy(\.items.isEmpty) }

    /// The weeks of a stretch of program days. Paused days belong to no week.
    /// - Parameter today: times hang on when somebody really got up, so in the running week "every day" takes today's. Otherwise the
    ///   plan would say 8:17 for something that today's list has at 7:04.
    public static func weeks(_ days: [ProgramDay], today: DayKey? = nil) -> [ProgramWeekPlan] {
        var groups: [[ProgramDay]] = []
        for day in days {
            guard let number = day.weekNumber else { continue }
            if let last = groups.indices.last, groups[last].first?.weekNumber == number { groups[last].append(day) } else { groups.append([day]) }
        }
        return groups.compactMap { ProgramWeekPlan($0, today: today) }
    }

    private init?(_ days: [ProgramDay], today: DayKey?) {
        guard let start = days.first, let end = days.last, let number = start.weekNumber else { return nil }
        // An item is "every day" when it is on every day of the week. A rule may have changed it on one or two of them.
        var present: [String: Int] = [:], plain: [String: Int] = [:]
        for item in days.flatMap(\.items) {
            present[Self.key(item), default: 0] += 1
            if item.change == nil { plain[Self.key(item), default: 0] += 1 }
        }
        let daily = Set(present.filter { days.count >= 3 && $0.value >= days.count && (plain[$0.key] ?? 0) >= max(3, days.count - 2) }.keys)
        var everyDay: [PlannedItem] = [], seen: Set<String> = []
        // Today first when it is in this week, then the days after it.
        let isRunning = today.map { start.day <= $0 && $0 <= end.day } ?? false
        let order = isRunning ? days.filter { $0.day >= today ?? start.day } + days.filter { $0.day < today ?? start.day } : days
        for item in order.flatMap(\.items) where item.change == nil && daily.contains(Self.key(item)) && seen.insert(Self.key(item)).inserted { everyDay.append(item) }
        self.number = number
        first = start.day
        last = end.day
        phase = start.phase
        week = start.week
        self.everyDay = everyDay
        self.days = days.map { day in
            Day(day: day.day, items: day.items.filter { $0.change != nil || !daily.contains(Self.key($0)) }, notes: day.notes)
        }
    }

    /// The planned item with its time slot. A stand-in counts for the item it replaces.
    private static func key(_ item: PlannedItem) -> String { item.plannedKey.lowercased() + "#\(item.slot)" }
}

public extension Program {
    /// Items that wait until a rule or the person takes them, in the weeks they are for. Each key once.
    func onDemandItems(week: Int?) -> [ProgramItem] {
        var seen: Set<String> = []
        return items.filter { item in
            guard item.schedule.days == .onDemand, item.kind != .card else { return false }
            if let week, let weeks = item.schedule.weeks, !weeks.contains(week) { return false }
            if let week, let phase = item.schedule.phase, self.phase(inWeek: week)?.key.lowercased() != phase.lowercased() { return false }
            return seen.insert(item.key.lowercased()).inserted
        }
    }

    /// "8 weeks", "14 days", "No fixed end".
    var lengthText: String {
        guard let days else { return tr("No fixed end", "Ohne festes Ende") }
        guard days % 7 == 0, days >= 21 else { return days == 1 ? tr("1 day", "1 Tag") : tr("\(days) days", "\(days) Tage") }
        return tr("\(days / 7) weeks", "\(days / 7) Wochen")
    }
}
