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

/// All running programs of the person on one day, with the times and rules filled in from Hera's own numbers.
public struct Agenda: Sendable {
    public var day: DayKey
    public var days: [ProgramDay]
    public var items: [PlannedItem]
    public var titles: [String: String]

    public init(_ programs: [ActiveProgram], on day: DayKey, today: DayKey, values: [MetricID: [DayKey: Double]], modes: [DayKey: DayMode] = [:], clock: DayClock) {
        self.day = day
        let rules = RuleValues(metrics: values, modes: modes)
        days = programs.compactMap { active in
            guard active.run.ended.map({ $0 >= day }) ?? true, active.run.start <= day else { return nil }
            return ProgramSchedule(program: active.program, run: active.run, values: rules, clock: clock, today: today).day(day)
        }.filter { $0.number != nil || $0.isPaused }
        items = ProgramDay.agenda(days)
        titles = Dictionary(programs.map { ($0.program.key, $0.program.title) }) { _, new in new }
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

    /// For the buddy.
    public func plan(timeZone: TimeZone) -> [HeraPlanItem] {
        visible.map { item in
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

    /// Times that items hang on: last weeks' usual ones, this morning's real one and tonight's plan.
    public static func clock(wake: MetricSeries?, bed: MetricSeries?, tonight: BedtimePlan?, workouts: [WorkoutRecord], today: DayKey, timeZone: TimeZone) -> DayClock {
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
}
