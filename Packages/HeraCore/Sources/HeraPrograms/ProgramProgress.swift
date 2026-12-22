import Foundation
import HeraBase

/// Counted planned items. Items a rule or an illness took out are not in `planned`: following the plan's own rules is following the plan.
public struct Adherence: Codable, Hashable, Sendable {
    public var planned = 0
    public var done = 0
    public var partly = 0
    /// The person decided against it.
    public var skipped = 0
    /// Taken out by a rule or because of illness.
    public var leftOut = 0

    public init() {}

    /// 0…1, half a point for partly done; nil when nothing was planned.
    public var share: Double? { planned == 0 ? nil : (Double(done) + Double(partly) / 2) / Double(planned) }

    static func + (a: Adherence, b: Adherence) -> Adherence {
        var sum = a
        sum.planned += b.planned
        sum.done += b.done
        sum.partly += b.partly
        sum.skipped += b.skipped
        sum.leftOut += b.leftOut
        return sum
    }

    mutating func add(_ item: PlannedItem, today: DayKey) {
        guard item.item.counts else { return }
        switch item.state {
        case .done: planned += 1; done += 1
        case .partly: planned += 1; partly += 1
        case .skipped: planned += 1; skipped += 1
        case .leftOut: leftOut += 1
        // It counts on the day it moved to.
        case .moved: break
        // The day isn't over yet.
        case .open: if item.day < today { planned += 1 }
        }
    }
}

/// One target in one week.
public struct TargetProgress: Hashable, Identifiable, Sendable {
    public enum State: String, Sendable {
        case reached
        case notReached
        /// The week isn't over.
        case open
        /// Too many days without data to say.
        case unknown
    }

    public var target: ProgramTarget
    /// Weekly targets: sum or average so far. nil = no data.
    public var value: Double?
    /// Daily targets: days on which it was met, days with data, days it should be met.
    public var daysMet: Int
    public var daysKnown: Int
    public var daysWanted: Int
    public var state: State

    public var id: String { target.key }

    /// "Steps: 4 of 5 days", "Zones 2 and 3: 2h 10m of at least 2h 30m".
    public var text: String {
        let metric = target.metric
        if target.period == .day { return "\(metric.title): " + tr("\(daysMet) of \(daysWanted) days", "\(daysMet) von \(daysWanted) Tagen") }
        guard let value else { return "\(metric.title): " + tr("no data yet", "noch keine Daten") }
        return "\(metric.title): \(metric.text(value)) (" + tr("target: ", "Ziel: ") + target.goal.text(metric) + ")"
    }
}

public struct ProgramWeekProgress: Hashable, Identifiable, Sendable {
    public var number: Int
    public var first: DayKey
    /// Last day so far.
    public var last: DayKey
    public var isComplete: Bool
    public var adherence: Adherence
    public var targets: [TargetProgress]
    /// Titles of the phase and the week, as written.
    public var phase: String
    public var kind: WeekKind

    public var id: Int { number }

    /// "9 of 10 done", without a judgement.
    public var text: String {
        guard adherence.planned > 0 else { return tr("Nothing planned", "Nichts geplant") }
        var parts = [tr("\(adherence.done) of \(adherence.planned) done", "\(adherence.done) von \(adherence.planned) erledigt")]
        if adherence.partly > 0 { parts.append(tr("\(adherence.partly) partly", "\(adherence.partly) teilweise")) }
        if adherence.leftOut > 0 { parts.append(tr("\(adherence.leftOut) left out by a rule", "\(adherence.leftOut) durch eine Regel entfallen")) }
        return parts.joined(separator: " · ")
    }
}

/// A test of the program.
public struct MilestoneProgress: Hashable, Identifiable, Sendable {
    public enum State: Hashable, Sendable {
        case planned
        /// Reached, maybe before the planned day.
        case reached(DayKey, value: Double?)
        /// Done, but the value is not there yet.
        case measured(DayKey, value: Double)
        case missed
    }

    public var item: ProgramItem
    public var day: DayKey
    public var state: State

    public var id: String { item.id + "|" + day.text }
}

/// How a program is going.
public struct ProgramProgress: Sendable {
    public let program: Program
    public let status: ProgramRun.Status
    public let weeks: [ProgramWeekProgress]
    public let milestones: [MilestoneProgress]
    public let total: Adherence
    /// 0…1 of the program's days; nil without an end.
    public let share: Double?
    public let lastDay: DayKey?
    /// How often rules changed the plan so far.
    public let changes: Int

    /// Days with data a finished week needs before Hera says "not reached": five of seven.
    /// With fewer, the missing days could have been the good ones.
    static let daysToJudge = 5

    /// - Parameter values: day values per metric, the same as for the rules. For minutes and steps, days on which Hera measured but nothing
    ///   happened belong in it as 0, otherwise a week with two workouts looks like a week with five unknown days.
    public init(_ schedule: ProgramSchedule, values: [MetricID: [DayKey: Double]]) {
        let program = schedule.program, today = schedule.today, run = schedule.run
        self.program = program
        status = run.status(of: program, today: today)
        lastDay = schedule.count.lastDay
        let until = min(lastDay ?? today, today)
        var weeks: [ProgramWeekProgress] = [], changes = 0
        var current: [ProgramDay] = []
        func close() {
            guard let first = current.first, let last = current.last, let number = first.weekNumber else { return }
            var adherence = Adherence()
            for item in current.flatMap(\.items) {
                adherence.add(item, today: today)
                if item.change?.rule != nil { changes += 1 }
            }
            let program = schedule.program(on: last.day)
            let isFinal = last.number.map { $0 % 7 == 0 || $0 == program.days } ?? false
            let isComplete = isFinal && last.day < today
            weeks.append(ProgramWeekProgress(number: number, first: first.day, last: last.day, isComplete: isComplete, adherence: adherence,
                                             targets: Self.targets(program, week: number, days: current.map(\.day), today: today, isComplete: isComplete, values: values),
                                             phase: first.phase?.title ?? "", kind: first.week?.kind ?? .normal))
            current = []
        }
        let days = schedule.days(run.start, until)
        for day in days where day.number != nil {
            if let week = current.first?.weekNumber, week != day.weekNumber { close() }
            current.append(day)
        }
        close()
        self.weeks = weeks
        self.changes = changes
        total = weeks.reduce(Adherence()) { $0 + $1.adherence }
        share = program.days.map { length in
            let done = days.last { $0.number != nil }?.number ?? 0
            return Stats.clamp(Double(done) / Double(max(length, 1)), 0, 1)
        }
        milestones = Self.milestones(schedule, days: days, values: values)
    }

    private static func targets(_ program: Program, week: Int, days: [DayKey], today: DayKey, isComplete: Bool, values: [MetricID: [DayKey: Double]]) -> [TargetProgress] {
        let phase = program.phase(inWeek: week)?.key.lowercased()
        return program.targets.filter { target in
            (target.weeks?.contains(week) ?? true) && (target.phase.map { $0.lowercased() == phase } ?? true)
        }.map { target in
            let known = days.compactMap { day in values[target.metric]?[day].map { (day: day, value: $0) } }.filter(\.value.isFinite)
            return target.period == .day ? daily(target, known, days: days.count, today: today, isComplete) : weekly(target, known.map(\.value), isComplete)
        }
    }

    private static func daily(_ target: ProgramTarget, _ known: [(day: DayKey, value: Double)], days: Int, today: DayKey, _ isComplete: Bool) -> TargetProgress {
        // Enough steps at noon stay enough. No coffee at noon says nothing about the evening.
        let isSafeEarly = !RuleValues.usesYesterday(target.metric) || target.metric.info.daily == .sum && [.atLeast, .above].contains(target.goal.comparison)
        let met = known.filter { ($0.day < today || isSafeEarly) && target.goal.isMet(by: $0.value) }.count
        // In a short or running week not more days than it has.
        let wanted = isComplete ? min(target.daysPerWeek ?? 7, days) : target.daysPerWeek ?? 7
        let state: TargetProgress.State = met >= wanted ? .reached : !isComplete ? .open : met + (days - known.count) >= wanted ? .unknown : .notReached
        return TargetProgress(target: target, value: nil, daysMet: met, daysKnown: known.count, daysWanted: wanted, state: state)
    }

    private static func weekly(_ target: ProgramTarget, _ known: [Double], _ isComplete: Bool) -> TargetProgress {
        var isSum = false
        let value: Double?
        switch target.metric.info.daily {
        case .sum: isSum = true; value = known.isEmpty ? nil : known.reduce(0, +)
        case .average: value = Stats.mean(known)
        case .latest: value = known.last
        }
        var state = TargetProgress.State.open
        if let value {
            let isMet = target.goal.isMet(by: value)
            let isEnough = known.count >= daysToJudge
            switch target.goal.comparison {
            // More days can only add to a sum.
            case .atLeast where isSum && isMet, .above where isSum && isMet: state = .reached
            case .atMost where isSum && !isMet, .below where isSum && !isMet: state = .notReached
            default: break
            }
            if state == .open, isComplete {
                if case .latest = target.metric.info.daily { state = isMet ? .reached : .notReached } else { state = isEnough ? (isMet ? .reached : .notReached) : .unknown }
            }
        } else if isComplete {
            state = .unknown
        }
        return TargetProgress(target: target, value: value, daysMet: 0, daysKnown: known.count, daysWanted: 0, state: state)
    }

    private static func milestones(_ schedule: ProgramSchedule, days: [ProgramDay], values: [MetricID: [DayKey: Double]]) -> [MilestoneProgress] {
        let today = schedule.today, run = schedule.run
        guard schedule.hasTests else { return [] }
        // Tests lie in the future too, so the whole program is needed, at most the length a program can have.
        let last = schedule.count.lastDay ?? today
        let future = last > today ? schedule.days(max(today + 1, run.start), last) : []
        var result: [MilestoneProgress] = []
        for planned in (days + future).flatMap(\.items) where planned.item.kind == .test {
            if case .moved = planned.state { continue }
            if planned.state == .leftOut { continue }
            let item = planned.item
            let isDone = planned.state == .done || planned.state == .partly
            // Done on another device, and the value stayed there: not missed.
            var state = planned.day < today && !isDone ? MilestoneProgress.State.missed : .planned
            if let metric = item.metric, let goal = item.goal {
                // The value counts whenever it comes from the program's time, not only on the day of the test.
                let first = values[metric]?.filter { $0.key >= run.start && $0.key <= min(planned.day, today) && goal.isMet(by: $0.value) }.min { $0.key < $1.key }
                if let value = planned.mark?.value {
                    state = goal.isMet(by: value) ? .reached(planned.day, value: value) : .measured(planned.day, value: value)
                } else if let first {
                    state = .reached(first.key, value: first.value)
                } else if planned.day <= today, let value = values[metric]?[planned.day] {
                    state = .measured(planned.day, value: value)
                }
            } else if isDone {
                state = .reached(planned.day, value: planned.mark?.value)
            }
            result.append(MilestoneProgress(item: item, day: planned.day, state: state))
        }
        return result
    }

    // MARK: Words

    /// "Week 3 of 8", "Paused since Tuesday", "Finished on 12 March".
    public var statusText: String {
        switch status {
        case .upcoming(let days): return days == 1 ? tr("Starts tomorrow", "Beginnt morgen") : tr("Starts in \(days) days", "Beginnt in \(days) Tagen")
        case .running(let day, let week):
            guard let length = program.days, let weeks = program.weekCount else { return tr("Week \(week)", "Woche \(week)") }
            return length < 21 ? tr("Day \(day) of \(length)", "Tag \(day) von \(length)") : tr("Week \(week) of \(weeks)", "Woche \(week) von \(weeks)")
        case .paused(let day, _):
            return tr("Paused since \(HeraFormat.day(day)). It goes on where you stopped.", "Pausiert seit \(HeraFormat.day(day)). Es geht dort weiter, wo du aufgehört hast.")
        case .finished(let day): return tr("Finished on \(HeraFormat.day(day))", "Abgeschlossen am \(HeraFormat.day(day))")
        case .stopped(let day): return tr("Stopped on \(HeraFormat.day(day))", "Beendet am \(HeraFormat.day(day))")
        }
    }

    /// One honest sentence about the last finished week, or the running one.
    public var comment: String {
        guard let week = weeks.last(where: \.isComplete) ?? weeks.last, let share = week.adherence.share else {
            return tr("Nothing to look back on yet.", "Noch nichts zum Zurückschauen.")
        }
        let counted = tr("Week \(week.number): \(week.adherence.done) of \(week.adherence.planned) done.", "Woche \(week.number): \(week.adherence.done) von \(week.adherence.planned) erledigt.")
        switch share {
        case 0.85...: return counted + " " + tr("The plan fits your week.", "Der Plan passt in deine Woche.")
        case 0.5..<0.85: return counted + " " + tr("A good part. That is enough to see an effect if it stays like this.", "Ein guter Teil. Das reicht, um etwas zu merken, wenn es so bleibt.")
        // Dropping items beats dropping the program.
        default: return counted + " " + tr("Maybe the plan is too full right now. Keep the two items that matter most to you and leave the rest.",
                                            "Vielleicht ist der Plan gerade zu voll. Behalte die zwei Punkte, die dir am wichtigsten sind, und lass den Rest.")
        }
    }

    /// Facts for the buddy, in the app's language. Only what is known; no judgement.
    public func buddySummary(today: ProgramDay?) -> String {
        var lines = ["\(program.title): \(statusText)"]
        if !program.goal.isEmpty { lines.append(tr("Goal: ", "Ziel: ") + program.goal) }
        if let phase = today?.phase { lines.append(tr("Phase: ", "Phase: ") + phase.title) }
        for week in weeks.suffix(4) {
            var line = tr("Week \(week.number): ", "Woche \(week.number): ") + week.text
            let targets = week.targets.filter { $0.state != .unknown }.map(\.text)
            if !targets.isEmpty { line += ". " + targets.joined(separator: "; ") }
            lines.append(line)
        }
        if changes > 0 { lines.append(tr("Changes by rules so far: \(changes)", "Änderungen durch Regeln bisher: \(changes)")) }
        for item in today?.items ?? [] {
            if let reason = item.reason { lines.append(reason) } else { lines.append(tr("Today: ", "Heute: ") + "\(item.item.title), \(item.timeText)" + (item.state == .done ? tr(", done", ", erledigt") : "")) }
        }
        for milestone in milestones where milestone.state == .planned { lines.append(tr("Coming up: ", "Kommt noch: ") + "\(milestone.item.title), \(HeraFormat.day(milestone.day))") }
        return lines.joined(separator: "\n")
    }
}

/// How far a goal is.
public struct GoalProgress: Hashable, Sendable {
    public var plan: GoalPlan
    public var start: Double
    public var current: Double
    public var currentDay: DayKey
    /// 0…1 of the way from the start to the goal.
    public var share: Double
    public var isReached: Bool
    /// Share of the time that is over; nil without a date.
    public var timeShare: Double?
    public var daysLeft: Int?

    /// A single day says little about steps or sleep, so a week is averaged.
    private static let window = 7

    /// The average of the week that ends with `day`. Today's steps still grow, so today only counts once it raises the average:
    /// 300 steps at breakfast would take back a goal that was reached.
    public static func weekAverage(_ metric: MetricID, _ values: [DayKey: Double], until day: DayKey, today: DayKey) -> Double? {
        func mean(_ last: DayKey) -> Double? { Stats.mean(last.lastDays(window).compactMap { values[$0] }.filter(\.isFinite)) }
        guard day == today, metric.info.daily == .sum, RuleValues.usesYesterday(metric), let over = mean(day - 1) else { return mean(day) }
        return values[day] == nil ? over : max(over, mean(day) ?? over)
    }

    /// nil when there is no value to compare with.
    /// - Parameter began: the day the goal was set.
    public init?(_ plan: GoalPlan, values: [DayKey: Double], began: DayKey, today: DayKey) {
        func value(_ day: DayKey) -> Double? {
            if case .latest = plan.metric.info.daily {
                return day.lastDays(RuleValues.latestIsGoodFor).reversed().lazy.compactMap { values[$0] }.first(where: \.isFinite)
            }
            return Self.weekAverage(plan.metric, values, until: day, today: today)
        }
        guard let current = value(today), let start = plan.from ?? value(began) ?? value(began + Self.window - 1) else { return nil }
        self.plan = plan
        self.start = start
        self.current = current
        currentDay = today
        isReached = plan.goal.isMet(by: current)
        // For a range the nearer end is the goal.
        let end = plan.goal.upper.map { start > max($0, plan.goal.value) ? max($0, plan.goal.value) : min($0, plan.goal.value) } ?? plan.goal.value
        share = isReached ? 1 : abs(end - start) < 1e-9 ? 0 : Stats.clamp((current - start) / (end - start), 0, 1)
        timeShare = plan.by.flatMap { by in by > began ? Stats.clamp(Double(today - began) / Double(by - began), 0, 1) : nil }
        daysLeft = plan.by.map { max(0, $0 - today) }
    }

    /// "82.4 kg now, goal at most 78 kg. 40% of the way, 35 days left."
    public var text: String {
        let metric = plan.metric, now = metric.text(current), goal = plan.goal.text(metric)
        if isReached { return tr("Reached: \(now) (goal: \(goal)).", "Erreicht: \(now) (Ziel: \(goal)).") }
        let percent = HeraFormat.number(share * 100)
        let left = daysLeft.map { $0 > 0 ? tr(", \($0) days left", ", noch \($0) Tage") : tr(", the date has passed", ", das Datum ist vorbei") } ?? ""
        return tr("Now \(now), goal \(goal). \(percent)% of the way\(left).", "Jetzt \(now), Ziel \(goal). \(percent) % des Wegs\(left).")
    }
}
