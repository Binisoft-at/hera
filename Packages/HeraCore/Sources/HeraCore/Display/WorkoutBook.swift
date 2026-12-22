import Foundation
import HeraBase

/// A workout with the name the person knows it by.
public struct WorkoutEntry: Equatable, Identifiable, Sendable {
    public var workout: WorkoutRecord
    public var name: String
    public var day: DayKey

    public var id: UUID { workout.id }

    public init(workout: WorkoutRecord, name: String, day: DayKey) {
        self.workout = workout
        self.name = name
        self.day = day
    }

    /// "45m · 6.2 km · 410 kcal", only what is known.
    public var detail: String {
        var parts = [HeraFormat.duration(minutes: workout.activeMinutes)]
        if let meters = workout.distanceMeters, meters >= 50 { parts.append(HeraFormat.distance(meters: meters)) }
        if let sets = workout.georgeCompletedSets, sets > 0 { parts.append(sets == 1 ? tr("1 set", "1 Satz") : tr("\(sets) sets", "\(sets) Sätze")) }
        if let energy = workout.activeKcal, energy >= 1 { parts.append(HeraFormat.number(energy) + "\u{00A0}kcal") }
        return parts.joined(separator: " · ")
    }
}

public enum WorkoutGrouping: String, CaseIterable, Identifiable, Sendable {
    case week, month

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .week: tr("Weeks", "Wochen")
        case .month: tr("Months", "Monate")
        }
    }
}

/// The workouts of one week or month, newest first.
public struct WorkoutGroup: Equatable, Identifiable, Sendable {
    /// First day of the week or month.
    public var start: DayKey
    public var title: String
    public var entries: [WorkoutEntry]

    public var id: DayKey { start }
    public var minutes: Double { entries.reduce(0) { $0 + $1.workout.activeMinutes } }

    /// "4 workouts · 3h 20m".
    public var summary: String {
        let count = entries.count == 1 ? tr("1 workout", "1 Training") : tr("\(entries.count) workouts", "\(entries.count) Trainings")
        return count + " · " + HeraFormat.duration(minutes: minutes)
    }
}

/// All workouts, ready for a list: filtered, searched and grouped.
public enum WorkoutBook {
    public static func groups(_ entries: [WorkoutEntry], by grouping: WorkoutGrouping, today: DayKey) -> [WorkoutGroup] {
        let sorted = entries.sorted { $0.workout.start > $1.workout.start }
        var groups: [WorkoutGroup] = []
        for entry in sorted {
            let start = grouping == .week ? entry.day.weekStart : entry.day.monthStart
            if let last = groups.indices.last, groups[last].start == start {
                groups[last].entries.append(entry)
            } else if let known = groups.firstIndex(where: { $0.start == start }) {
                // A workout over midnight can belong to a day before the one that started earlier.
                groups[known].entries.append(entry)
            } else {
                groups.append(WorkoutGroup(start: start, title: title(start, grouping, today: today), entries: [entry]))
            }
        }
        return groups
    }

    /// "This week", "Last week", "14 – 20 December", "December", "December 2025".
    static func title(_ start: DayKey, _ grouping: WorkoutGrouping, today: DayKey) -> String {
        switch grouping {
        case .month: return HeraFormat.month(start.month) + (start.year == today.year ? "" : " \(start.year)")
        case .week:
            if start == today.weekStart { return tr("This week", "Diese Woche") }
            if start == today.weekStart - 7 { return tr("Last week", "Letzte Woche") }
            let end = start + 6
            let isShort = start.month == end.month && start.year == end.year
            let first = isShort ? (HeraLanguage.isGerman ? "\(start.dayOfMonth)." : "\(start.dayOfMonth)") : HeraFormat.day(start)
            return first + " – " + HeraFormat.day(end, withYear: end.year != today.year)
        }
    }

    /// The kinds in the list, the most frequent first.
    public static func kinds(_ entries: [WorkoutEntry]) -> [ActivityKind] {
        var counts: [ActivityKind: Int] = [:]
        for entry in entries { counts[entry.workout.kind, default: 0] += 1 }
        return counts.sorted { ($1.value, $0.key.title) < ($0.value, $1.key.title) }.map(\.key)
    }

    /// Every word must be found in the name, the kind, the app or the date. Upper case and accents don't matter.
    public static func find(_ entries: [WorkoutEntry], kind: ActivityKind?, text: String) -> [WorkoutEntry] {
        let words = plain(text).split(separator: " ")
        return entries.filter { entry in
            guard kind == nil || entry.workout.kind == kind else { return false }
            guard !words.isEmpty else { return true }
            let place = plain([entry.name, entry.workout.kind.title, entry.workout.sourceName ?? "", HeraFormat.day(entry.day, withYear: true),
                               HeraFormat.weekday(entry.day.weekday)].joined(separator: " "))
            return words.allSatisfy { place.contains($0) }
        }
    }

    private static func plain(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")) }
}
