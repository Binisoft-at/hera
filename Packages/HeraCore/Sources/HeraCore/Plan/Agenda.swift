import Foundation
import HeraBase
import HeraBuddy
import HeraPrograms
import HeraSleep

/// A program with the run the person started.
public struct ActiveProgram: Sendable, Identifiable {
    public var program: Program
    public var run: ProgramRun

    public init(program: Program, run: ProgramRun) {
        self.program = program
        self.run = run
    }

    public var id: String { program.key }
}

/// What a coming day holds for somebody who follows a training program.
public enum PlannedTraining: Equatable, Sendable {
    /// `count` sessions are planned, this is the first one.
    case session(title: String, symbol: String, count: Int)
    case rest
}

/// All running programs of the person on one day, with the times and rules filled in from Hera's own numbers.
public struct Agenda: Sendable {
    public var day: DayKey
    public var days: [ProgramDay]
    public var items: [PlannedItem]
    public var titles: [String: String]
    /// nil without a training program on this day: a program for better sleep has no rest days.
    public var training: PlannedTraining?

    public init(_ programs: [ActiveProgram], on day: DayKey, today: DayKey, values: [MetricID: [DayKey: Double]], modes: [DayKey: DayMode] = [:], clock: DayClock) {
        self.day = day
        let rules = RuleValues(metrics: values, modes: modes)
        days = programs.compactMap { active in
            guard active.run.ended.map({ $0 >= day }) ?? true, active.run.start <= day else { return nil }
            return ProgramSchedule(program: active.program, run: active.run, values: rules, clock: clock, today: today).day(day)
        }.filter { $0.number != nil || $0.isPaused }
        items = ProgramDay.agenda(days)
        titles = Dictionary(programs.map { ($0.program.key, $0.program.title) }) { _, new in new }
        let sessions = visible.filter(\.item.isTraining)
        let running = Set(days.filter { $0.number != nil && !$0.isPaused }.map(\.program))
        if let first = sessions.first {
            training = .session(title: first.item.title, symbol: first.item.symbol, count: sessions.count)
        } else if programs.contains(where: { running.contains($0.program.key) && $0.program.items.contains(where: \.isTraining) }) {
            training = .rest
        }
    }

    /// What still counts for "3 of 5 done".
    public var counted: [PlannedItem] {
        items.filter { item in
            guard item.item.counts else { return false }
            switch item.state {
            case .leftOut, .moved: return false
            default: return true
            }
        }
    }

    public var doneCount: Int { counted.count { $0.state == .done } }

    /// What comes next in one program. The same rule as the buddy's, so both name the same step: the first open one that isn't over for
    /// more than an hour, else the first open one. A coffee that is over for today only when nothing else is left.
    /// - Parameter minute: minutes since the day's midnight.
    public func next(in program: String, at minute: Int) -> PlannedItem? {
        let open = visible.filter { $0.program == program && $0.item.kind.counts && $0.state != .done }, left = open.filter { !$0.isEnough }
        return left.first { $0.waitsForWorkout || ($0.minute.map { $0 > minute - 60 } ?? true) } ?? left.first ?? open.first
    }

    /// For the buddy: only what can be ticked off. A coffee that is over for today is no next step, unless it is all that is left.
    public func plan(timeZone: TimeZone) -> [HeraPlanItem] {
        let steps = visible.filter { $0.item.kind.counts }, hasMore = steps.contains { $0.state != .done && !$0.isEnough }
        return steps.filter { !$0.isEnough || $0.state == .done || !hasMore }.map { item in
            HeraPlanItem(id: item.id, title: item.item.title, time: item.waitsForWorkout ? nil : item.minute.map { ClockTime(minutes: $0) },
                         minutes: item.item.plannedSeconds.map { $0 / 60 }, isDone: item.state == .done, isSession: item.item.kind == .session)
        }
    }

    /// For widgets and the watch.
    public func snapshotItems(timeZone: TimeZone) -> [HeraSnapshot.PlanItem] {
        visible.filter { $0.item.kind != .card }.map { item in
            HeraSnapshot.PlanItem(program: item.program, key: item.snapshotKey, title: item.item.title, symbol: item.item.symbol,
                                  time: item.waitsForWorkout ? nil : item.date(timeZone: timeZone), minutes: item.item.plannedSeconds.map { $0 / 60 },
                                  isDone: item.state == .done)
        }
    }

    /// The item a tap on the watch was about.
    public func item(program: String, snapshotKey: String) -> PlannedItem? { items.first { $0.program == program && $0.snapshotKey == snapshotKey } }

    private var visible: [PlannedItem] {
        items.filter { item in
            switch item.state {
            case .leftOut, .moved, .skipped: return false
            default: return true
            }
        }
    }

    /// Times that items hang on: last weeks' usual ones, this morning's real one, tonight's plan and the coffee drunk so far.
    public static func clock(wake: MetricSeries?, bed: MetricSeries?, tonight: BedtimePlan?, caffeine: CaffeineDay? = nil, workouts: [WorkoutRecord],
                             today: DayKey, timeZone: TimeZone) -> DayClock {
        func usual(_ series: MetricSeries?, _ fallback: Int) -> ClockTime {
            let values = series?.dictionary(from: today - 21, to: today - 1).values.map { $0 } ?? []
            return ClockTime(minutes: Int((Stats.median(values) ?? Double(fallback)).rounded()))
        }
        var clock = DayClock(wake: usual(wake, 7 * 60), bed: usual(bed, 23 * 60))
        for (day, minutes) in wake?.dictionary(from: today - 14, to: today) ?? [:] { clock.wakes[day] = ClockTime(minutes: Int(minutes.rounded())) }
        if let tonight {
            clock.beds[tonight.day - 1] = ClockTime(tonight.lightsOut, timeZone: timeZone)
            if tonight.day > today { clock.wakes[tonight.day] = ClockTime(tonight.wake, timeZone: timeZone) }
        }
        // Between midnight and a late bedtime the caffeine still belongs to the evening before, not to the new day's plan.
        if let caffeine, DayKey(caffeine.bedtime.addingTimeInterval(-12 * 3_600), timeZone: timeZone) == caffeine.day {
            func minute(_ date: Date) -> Int { ClockTime(date, timeZone: timeZone).minutes }
            clock.lastCoffees[caffeine.day] = caffeine.lastCoffee.map { LastCoffee.until(minute($0)) } ?? .enough(since: caffeine.lastDose.map(minute))
        }
        for workout in workouts {
            let day = DayKey(workout.end, timeZone: timeZone), time = ClockTime(workout.end, timeZone: timeZone)
            clock.workoutEnds[day] = max(clock.workoutEnds[day] ?? time, time)
        }
        return clock
    }
}

public extension PlannedItem {
    /// Item and slot in one text ("walk#1").
    var snapshotKey: String { slot == 0 ? item.key : "\(item.key)#\(slot)" }

    /// Whether a tick from the watch still changes something. One that waited for hours must not replace a session that was finished on the iPhone meanwhile.
    func takesTick(isDone: Bool, at date: Date) -> Bool {
        isDone != (state == .done) && mark?.at ?? .distantPast <= date
    }

    /// The mark for a tick by hand. What a session done in part has counted stays.
    func ticked(at date: Date) -> DoneMark {
        guard var known = mark, known.state == .partly else { return mark(at: date) }
        known.state = .done
        known.at = date
        return known
    }

    /// What to keep when a session is done once more on the same day; nil = the entry that is there. Done stays done, also when the second time ends early.
    func merged(_ new: DoneMark) -> DoneMark? {
        guard state == .done, new.state != .done else { return new }
        // A tick by hand knows nothing about the session itself.
        guard mark?.seconds == nil, mark?.answers.isEmpty ?? true else { return nil }
        var new = new
        new.state = .done
        return new
    }
}
