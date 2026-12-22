import Foundation
import HeraBase
import HeraPrograms
import HeraReadiness
import HeraSleep

/// Something that happened, or is planned, at a time of the day.
public struct DayEvent: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case wake, sleep, nap, caffeine, mindful, mood, meal, windDown
        case workout(UUID)
        /// Ticked off in a program. The key is nil when several programs are behind it.
        case plan(program: String?)
    }

    public var id: String
    public var kind: Kind
    public var date: Date
    public var symbol: String
    public var title: String
    /// Large at the end of the row: "46m", "85 mg".
    public var value: String?
    /// Small under the title.
    public var detail: String?
    /// Planned, not over yet.
    public var isAhead: Bool

    init(_ id: String, _ kind: Kind, _ date: Date, _ symbol: String, _ title: String, value: String? = nil, detail: String? = nil, isAhead: Bool = false) {
        self.id = id
        self.kind = kind
        self.date = date
        self.symbol = symbol
        self.title = title
        self.value = value
        self.detail = detail
        self.isAhead = isAhead
    }

    /// The page behind it. nil when the event has its own page or none.
    public var metric: MetricID? {
        switch kind {
        case .wake, .sleep, .nap, .windDown: .sleepScore
        case .caffeine: .caffeine
        case .mindful: .mindfulMinutes
        case .meal: .nutrition
        case .mood: .mood
        case .workout, .plan: nil
        }
    }
}

/// The day in the order it happened, from waking up to falling asleep.
public struct DayTimeline: Equatable, Sendable {
    public var day: DayKey
    public var timeZone: TimeZone
    public var events: [DayEvent]

    /// Marks closer together than this become one row: people tick off several things at once.
    private static let together: TimeInterval = 600

    /// - Parameters:
    ///   - next: the record of the following day, for the moment this day ended.
    ///   - lastMeal: from the journal. A time before 04:00 belongs to the following night.
    ///   - bedtime: the plan for tonight, only for today.
    ///   - names: names of workouts that have one of their own.
    public init(record: DayRecord, next: DayRecord? = nil, mindful: [DateInterval] = [], mood: [TimedSample] = [], plan: [PlannedItem] = [],
                lastMeal: ClockTime? = nil, bedtime: BedtimePlan? = nil, names: [UUID: String] = [:], now: Date) {
        let zone = record.timeZone, day = record.day
        self.day = day
        timeZone = zone
        var all: [DayEvent] = []
        if let night = record.night {
            // The score has the name it has on the ring. It also says what the hours at the end of the row are.
            let score = night.score.value.map { MetricID.sleepScore.title + "\u{00A0}" + MetricID.sleepScore.text($0) }
            all.append(DayEvent("wake", .wake, night.wokeUp, "sun.horizon.fill", tr("Woke up", "Aufgewacht"), value: HeraFormat.duration(minutes: night.asleepMinutes),
                                detail: score ?? tr("Time asleep", "Geschlafen")))
        }
        for workout in record.workouts { all.append(Self.event(workout, name: names[workout.id])) }
        for nap in record.naps {
            all.append(DayEvent("nap-\(Int(nap.start.timeIntervalSince1970))", .nap, nap.start, "bed.double.fill", tr("Nap", "Nickerchen"),
                                value: HeraFormat.duration(minutes: nap.asleepMinutes)))
        }
        for (index, dose) in record.caffeineDoses.enumerated() where dose.value > 0 {
            all.append(DayEvent("caffeine-\(index)", .caffeine, dose.start, "cup.and.saucer.fill", MetricID.caffeine.title, value: MetricID.caffeine.text(dose.value)))
        }
        for part in Self.joined(mindful) where part.duration >= 60 {
            all.append(DayEvent("mindful-\(Int(part.start.timeIntervalSince1970))", .mindful, part.start, "brain.head.profile", MetricID.mindfulMinutes.title,
                                value: HeraFormat.duration(minutes: part.duration / 60)))
        }
        for (index, sample) in mood.enumerated() {
            guard let step = CheckIn.mood(fromValence: sample.value) else { continue }
            all.append(DayEvent("mood-\(index)", .mood, sample.start, "face.smiling", CheckIn.Item.mood.title, value: tr("\(step) of 5", "\(step) von 5")))
        }
        if let lastMeal {
            let isAfterMidnight = lastMeal.minutes < 240
            all.append(DayEvent("meal", .meal, lastMeal.date(on: isAfterMidnight ? day + 1 : day, timeZone: zone), "fork.knife", tr("Last meal", "Letzte Mahlzeit")))
        }
        all += Self.marks(plan, on: day, zone: zone)
        if let night = next?.night, night.fellAsleep > day.start(in: zone).addingTimeInterval(43_200) {
            all.append(DayEvent("sleep", .sleep, night.fellAsleep, "moon.zzz.fill", tr("Fell asleep", "Eingeschlafen")))
        } else if let bedtime {
            if bedtime.windDown > now {
                all.append(DayEvent("wind-down", .windDown, bedtime.windDown, "moon.haze.fill", tr("Wind down", "Runterkommen"), detail: tr("Planned", "Geplant"), isAhead: true))
            }
            if bedtime.lightsOut > now {
                all.append(DayEvent("lights-out", .sleep, bedtime.lightsOut, "moon.zzz.fill", tr("Lights out", "Licht aus"), detail: tr("Planned", "Geplant"), isAhead: true))
            }
        }
        // The same moment twice keeps the order it was added in: waking up comes first.
        events = all.enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element)
    }

    public var doneCount: Int { events.count { !$0.isAhead } }

    public func timeText(_ event: DayEvent) -> String { ClockTime(event.date, timeZone: timeZone).text }

    /// What fits on a card: the newest things that happened and the next one that is planned.
    public func short(_ count: Int) -> [DayEvent] {
        guard events.count > count, count > 0 else { return events }
        let done = events.filter { !$0.isAhead }, ahead = events.filter(\.isAhead).prefix(1)
        return Array(done.suffix(max(0, count - ahead.count)) + ahead)
    }

    private static func event(_ workout: WorkoutRecord, name: String?) -> DayEvent {
        var parts: [String] = []
        if let meters = workout.distanceMeters, meters >= 100 { parts.append("\(HeraFormat.number(meters / 1_000, decimals: 1)) km") }
        if let kcal = workout.activeKcal, kcal >= 1 { parts.append("\(HeraFormat.number(kcal)) kcal") }
        return DayEvent("workout-\(workout.id.uuidString)", .workout(workout.id), workout.start, workout.kind.symbol, name ?? workout.title ?? workout.kind.title,
                        value: HeraFormat.duration(minutes: workout.activeMinutes), detail: parts.isEmpty ? nil : parts.joined(separator: " · "))
    }

    /// Meditation apps often save one session in several pieces.
    private static func joined(_ parts: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for part in parts.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, part.start.timeIntervalSince(last.end) <= 120 {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, part.end))
            } else {
                result.append(part)
            }
        }
        return result
    }

    /// What was ticked off, at the time it was ticked. A mark set on another day counts at the time the plan had in mind.
    /// Sessions Apple Health already shows as a workout aren't listed twice.
    private static func marks(_ plan: [PlannedItem], on day: DayKey, zone: TimeZone) -> [DayEvent] {
        let done = plan.compactMap { item -> (item: PlannedItem, date: Date)? in
            guard item.state == .done || item.state == .partly, let mark = item.mark else { return nil }
            if let at = mark.at, DayKey(at, timeZone: zone) == day { return (item, at) }
            return item.date(timeZone: zone).map { (item, $0) }
        }.sorted { $0.date < $1.date }
        var groups: [[(item: PlannedItem, date: Date)]] = []
        for entry in done {
            if let first = groups.last?.first, entry.date.timeIntervalSince(first.date) <= together { groups[groups.count - 1].append(entry) } else { groups.append([entry]) }
        }
        return groups.compactMap { group -> DayEvent? in
            guard let first = group.first else { return nil }
            let keys = Set(group.map(\.item.program)), id = "plan-\(first.item.id)"
            guard group.count > 1 else {
                return DayEvent(id, .plan(program: first.item.program), first.date, "checkmark.circle.fill", first.item.item.title, detail: tr("Done", "Erledigt"))
            }
            return DayEvent(id, .plan(program: keys.count == 1 ? keys.first : nil), first.date, "checkmark.circle.fill",
                            tr("\(group.count) things done", "\(group.count) Punkte erledigt"), detail: group.map(\.item.item.title).joined(separator: ", "))
        }
    }
}

/// The days of a month in rows of seven, Monday first. nil = the empty fields before the 1st and after the last day.
public struct MonthGrid: Equatable, Sendable {
    public var month: DayKey
    public var days: [DayKey?]

    public init(_ day: DayKey) {
        month = day.monthStart
        let last = Self.next(month) - 1
        let before = month.weekday - 1, count = last - month + 1
        let after = (7 - (before + count) % 7) % 7
        days = Array(repeating: nil, count: before) + DayKey.range(month, last).map(Optional.some) + Array(repeating: nil, count: after)
    }

    public var title: String { "\(HeraFormat.month(month.month)) \(month.year)" }

    /// The month `count` months later, or earlier.
    public func moved(by count: Int) -> MonthGrid {
        let index = month.year * 12 + (month.month - 1) + count
        let year = Int((Double(index) / 12).rounded(.down))
        return MonthGrid(DayKey(year: year, month: index - year * 12 + 1, day: 1))
    }

    /// Every month from the one of `first` to the one of `last`, oldest first.
    public static func range(_ first: DayKey, _ last: DayKey) -> [MonthGrid] {
        guard first <= last else { return [MonthGrid(last)] }
        let count = (last.year - first.year) * 12 + last.month - first.month
        let start = MonthGrid(first)
        return (0...count).map { start.moved(by: $0) }
    }

    private static func next(_ month: DayKey) -> DayKey {
        month.month == 12 ? DayKey(year: month.year + 1, month: 1, day: 1) : DayKey(year: month.year, month: month.month + 1, day: 1)
    }
}
