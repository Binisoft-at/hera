import Foundation
import HeraBase

/// The last coffee of a day, worked out from what was drunk so far.
public enum LastCoffee: Hashable, Sendable {
    /// Minutes after the day's midnight.
    case until(Int)
    /// There was enough. The minute of the last one, when there was one on this day.
    case enough(since: Int?)
}

/// The times that anchored items hang on.
public struct DayClock: Sendable {
    /// Usual times, used on every day without its own.
    public var wake: ClockTime
    public var bed: ClockTime
    /// Known or planned times of single days, for example from the wake-up of this morning.
    public var wakes: [DayKey: ClockTime]
    public var beds: [DayKey: ClockTime]
    /// When the last workout of a day ended.
    public var workoutEnds: [DayKey: ClockTime]
    /// Where it is known, the plan shows it in place of its own rule, so that Hera never names two times.
    public var lastCoffees: [DayKey: LastCoffee] = [:]

    public init(wake: ClockTime, bed: ClockTime, wakes: [DayKey: ClockTime] = [:], beds: [DayKey: ClockTime] = [:], workoutEnds: [DayKey: ClockTime] = [:]) {
        self.wake = wake
        self.bed = bed
        self.wakes = wakes
        self.beds = beds
        self.workoutEnds = workoutEnds
    }

    /// Minutes after the day's midnight. A bedtime after midnight belongs to the evening before, so it is more than 1,440.
    func bedMinute(_ day: DayKey) -> Int {
        let bed = (beds[day] ?? self.bed).minutes, wake = (wakes[day] ?? self.wake).minutes
        return bed <= wake ? bed + 1_440 : bed
    }

    func wakeMinute(_ day: DayKey) -> Int { (wakes[day] ?? wake).minutes }

    /// nil = not known (yet).
    func minute(_ time: TimeRule, on day: DayKey) -> Int? {
        switch time {
        case .anytime: return nil
        case .clock(let clock): return clock.minutes
        // Half an hour after waking up there is time; midday and afternoon are the usual meal and break; two and a half hours
        // before bed is dinner time for most people. The person can move every item.
        case .part(.morning): return wakeMinute(day) + 30
        case .part(.noon): return 750
        case .part(.afternoon): return 930
        case .part(.evening): return bedMinute(day) - 150
        case .wake(let offset): return wakeMinute(day) + offset
        case .bed(let offset): return bedMinute(day) + offset
        case .afterWorkout(let offset): return workoutEnds[day].map { $0.minutes + offset }
        }
    }
}

/// Why an item looks different today. Codes and numbers; the sentence is made when it is shown.
public struct PlanChange: Codable, Hashable, Sendable {
    public enum Kind: Codable, Hashable, Sendable {
        /// It stands in for the item with this key and title.
        case insteadOf(key: String, title: String)
        /// The share that is left out.
        case shortened(by: Double)
        case leftOut
        case movedTo(DayKey)
        case movedFrom(DayKey)
        case shifted(minutes: Int)
        case added
    }

    public var kind: Kind
    /// Key of the rule; nil when the person or Hera itself did it.
    public var rule: String?
    public var evidence: [RuleEvidence]
    /// What the author wrote for this case.
    public var text: String

    public init(_ kind: Kind, rule: String? = nil, evidence: [RuleEvidence] = [], text: String = "") {
        self.kind = kind
        self.rule = rule
        self.evidence = evidence
        self.text = text
    }

    /// "Recovery is 28%, so today it is “Easy ride” instead of “Tempo ride”."
    public func reason(title: String) -> String {
        let action: String
        switch kind {
        case .insteadOf(_, let original): action = tr("today it is “\(title)” instead of “\(original)”", "heute „\(title)“ statt „\(original)“")
        case .shortened(let share):
            let percent = HeraFormat.number(share * 100)
            action = tr("today “\(title)” is \(percent)% shorter", "„\(title)“ ist heute \(percent) % kürzer")
        case .leftOut: action = tr("“\(title)” is off today", "„\(title)“ fällt heute aus")
        case .movedTo(let day): action = tr("“\(title)” moves to \(HeraFormat.weekday(day.weekday))", "„\(title)“ wandert auf \(HeraFormat.weekday(day.weekday))")
        case .movedFrom(let day): action = tr("“\(title)” comes from \(HeraFormat.weekday(day.weekday))", "„\(title)“ kommt von \(HeraFormat.weekday(day.weekday))")
        case .shifted(let minutes):
            let length = PlanDuration.text(Double(abs(minutes)) * 60)
            action = minutes < 0 ? tr("“\(title)” starts \(length) earlier", "„\(title)“ beginnt \(length) früher") : tr("“\(title)” starts \(length) later", "„\(title)“ beginnt \(length) später")
        case .added: action = tr("“\(title)” is added today", "„\(title)“ kommt heute dazu")
        }
        let sentence = action.prefix(1).uppercased() + action.dropFirst() + "."
        guard !evidence.isEmpty else { return sentence }
        let facts = evidence.map(\.text).joined(separator: tr(" and ", " und "))
        // German word order needs a new sentence here.
        return tr("\(facts), so \(action).", "\(facts). \(sentence)")
    }
}

/// One line of a day.
public struct PlannedItem: Hashable, Identifiable, Sendable {
    public enum State: Hashable, Sendable {
        case open, done, partly
        /// The person decided against it.
        case skipped
        /// A rule or an illness took it out. Not counted.
        case leftOut
        case moved(to: DayKey)
    }

    /// As it should be done today: replaced, shortened, or as written.
    public var item: ProgramItem
    /// Key of the program.
    public var program: String
    public var day: DayKey
    public var slot: Int
    public var time: TimeRule
    /// Minutes after the day's midnight, 1,440 or more after the next one. nil = any time.
    public var minute: Int?
    /// `minute` is only a guess: the real time comes when the workout has ended.
    public var waitsForWorkout: Bool
    public var state: State
    public var change: PlanChange?
    public var mark: DoneMark?
    /// The last coffee of a day that has already had enough: nothing is left to do.
    public var isEnough = false

    public var id: String { "\(program)|\(item.key)|\(day.text)|\(slot)|\(state.isAway ? "away" : "")" }

    /// The moment, right also on days when the clock changes.
    public func date(timeZone: TimeZone = .current) -> Date? {
        minute.map { minute in
            let days = Int((Double(minute) / 1_440).rounded(.down))
            return ClockTime(minutes: minute).date(on: day + days, timeZone: timeZone)
        }
    }

    /// "07:30", "After your workout" while the time isn't known, "10:06, no more today" for the coffee.
    public var timeText: String {
        let isTimed = minute != nil && !waitsForWorkout, text = isTimed ? ClockTime(minutes: minute ?? 0).text : time.title
        guard isEnough else { return text }
        let enough = LocalText.noMoreToday.text
        return isTimed ? "\(text), \(enough)" : enough.prefix(1).uppercased() + enough.dropFirst()
    }

    public var reason: String? { change?.reason(title: item.title) }

    /// The key a change of the plan was made for: of the original item when this one stands in.
    public var plannedKey: String { if case .insteadOf(let key, _)? = change?.kind { key } else { item.key } }

    /// The mark to store when the person ticks it off.
    public func mark(_ state: DoneMark.State = .done, count: Int? = nil, value: Double? = nil, seconds: Double? = nil, answers: [String: String] = [:], at: Date? = nil) -> DoneMark {
        DoneMark(item: item.key, day: day, slot: slot, state: state, count: count, value: value, seconds: seconds, answers: answers, at: at,
                 insteadOf: plannedKey == item.key ? nil : plannedKey)
    }

    /// True when a finished workout from Apple Health is this session: the same kind of sport and at least 60 % of the planned time.
    /// Less is a different, shorter workout; the person can still tick it off.
    public func isFulfilled(by kind: ActivityKind, seconds: Double) -> Bool {
        guard item.kind == .session || item.kind == .test, case .activity(let planned)? = item.activity, planned == kind || planned == .other, seconds > 0 else { return false }
        return seconds >= (item.plannedSeconds ?? 0) * 0.6
    }
}

private extension PlannedItem.State {
    var isAway: Bool { if case .moved = self { true } else { false } }
}

/// A program on one day.
public struct ProgramDay: Sendable, Identifiable {
    public struct Note: Hashable, Sendable {
        public var rule: String
        public var text: String
        public var evidence: [RuleEvidence]
    }

    public var program: String
    public var day: DayKey
    /// nil = before the start, paused or over.
    public var number: Int?
    public var isPaused: Bool
    public var phase: ProgramPhase?
    public var week: ProgramWeek?
    /// In the order of the day; items without a time come last.
    public var items: [PlannedItem]
    /// Rules that only have something to say.
    public var notes: [Note]
    /// Numbers some rules would need and Hera doesn't have for this day. The plan stays as written then.
    public var missing: [MetricID]

    public var id: String { program + "|" + day.text }
    public var weekNumber: Int? { number.map { ($0 + 6) / 7 } }

    /// What to do now: the next item with a time, otherwise the first one that is still open.
    /// - Parameter minute: minutes since midnight. An item stays next for a quarter of an hour after its time.
    public func next(at minute: Int) -> PlannedItem? {
        let open = items.filter { $0.state == .open }
        return open.first { ($0.minute ?? Int.min) >= minute - 15 } ?? open.first
    }

    /// The items of several programs on the same day, in the order of the day.
    public static func agenda(_ days: [ProgramDay]) -> [PlannedItem] { sorted(days.flatMap(\.items)) }

    static func sorted(_ items: [PlannedItem]) -> [PlannedItem] {
        items.enumerated().sorted { ($0.element.minute ?? Int.max, $0.offset) < ($1.element.minute ?? Int.max, $1.offset) }.map(\.element)
    }
}

/// Works out what a started program plans for any day.
public struct ProgramSchedule: Sendable {
    public let program: Program
    public let run: ProgramRun
    public let today: DayKey
    private let values: RuleValues
    private let clock: DayClock
    let count: ProgramRun.DayCount
    private let marks: [DayKey: [String: [Int: DoneMark]]]
    private let choices: [DayKey: [String: DayChoice.Action]]
    /// Items the person moved, by the day they go to.
    private let arrivals: [DayKey: [(key: String, from: DayKey)]]
    /// The program as it was on earlier days, oldest first, and at the end as it is now.
    private let editions: [Edition]

    private struct Edition {
        let program: Program
        /// Last day it counts for; nil = until today and on.
        let until: DayKey?
        let phases: [String: ProgramPhase]

        init(_ program: Program, until: DayKey?) {
            self.program = program
            self.until = until
            phases = Dictionary(program.phases.map { ($0.key.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        }
    }

    /// The items that count in one week, by edition and week.
    private typealias Pools = [[Int]: [ProgramItem]]

    /// A session is moved by rules three times at most. After that it is left out: a fourth day with the same reason is no plan any more.
    static let longestTrip = 3
    /// Days before a wanted day that can still send something to it: three moves of up to six days.
    private static let lookBack = 18

    public init(program: Program, run: ProgramRun, values: RuleValues = RuleValues(), clock: DayClock, today: DayKey) {
        self.program = program
        self.run = run
        self.today = today
        self.values = values
        self.clock = clock
        let count = run.dayCount(program, today: today)
        self.count = count
        var marks: [DayKey: [String: [Int: DoneMark]]] = [:]
        for mark in run.marks { marks[mark.day, default: [:]][mark.item.lowercased(), default: [:]][mark.slot] = mark }
        self.marks = marks
        var choices: [DayKey: [String: DayChoice.Action]] = [:], arrivals: [DayKey: [(key: String, from: DayKey)]] = [:]
        for choice in run.choices {
            if case .move(let to) = choice.action {
                // A move to a day the program doesn't have changes nothing.
                guard to != choice.day, let day = count.active(from: to), day != choice.day else { continue }
                choices[choice.day, default: [:]][choice.item.lowercased()] = .move(day)
                arrivals[day, default: []].append((choice.item.lowercased(), choice.day))
            } else {
                choices[choice.day, default: [:]][choice.item.lowercased()] = choice.action
            }
        }
        self.choices = choices
        self.arrivals = arrivals
        editions = run.earlier.sorted { $0.until < $1.until }.map { Edition($0.program, until: $0.until) } + [Edition(program, until: nil)]
    }

    private func edition(on day: DayKey) -> Int { editions.firstIndex { $0.until.map { day <= $0 } ?? true } ?? editions.count - 1 }

    /// What the program said on this day. A changed file only changes the days from then on.
    public func program(on day: DayKey) -> Program { editions[edition(on: day)].program }

    /// Tests of all editions.
    var hasTests: Bool { editions.contains { !$0.program.items(of: .test).isEmpty } }

    /// An item on its way through a day.
    private struct Entry {
        var item: ProgramItem
        var state = PlannedItem.State.open
        var change: PlanChange?
        var hops = 0
        /// Done, kept by the person or already changed by a rule: no further rule touches it.
        var isFixed = false
        var shift = 0
    }

    public func day(_ day: DayKey) -> ProgramDay { days(day, day).first ?? empty(day) }

    /// The days from `first` to `last`, both included.
    public func days(_ first: DayKey, _ last: DayKey) -> [ProgramDay] {
        guard first <= last else { return [] }
        var from = first, active = 0
        while from > run.start, active < Self.lookBack {
            from = from - 1
            if count.programDay(from) != nil { active += 1 }
        }
        var carried: [DayKey: [Entry]] = [:]
        var pools: Pools = [:]
        var result: [ProgramDay] = []
        for day in DayKey.range(from, last) {
            let planned = plan(day, &carried, &pools)
            if day >= first { result.append(planned) }
        }
        return result
    }

    private func empty(_ day: DayKey) -> ProgramDay {
        ProgramDay(program: program.key, day: day, number: nil, isPaused: count.isPaused(day), phase: nil, week: nil, items: [], notes: [], missing: [])
    }

    /// The versions of all items that count in a week. A version for this week or phase takes the place of the general one, on all days.
    private func pool(_ edition: Edition, week: Int) -> [ProgramItem] {
        func rank(_ item: ProgramItem) -> Int { (item.schedule.weeks == nil ? 0 : 2) + (item.schedule.phase == nil ? 0 : 1) }
        let fitting = edition.program.items.filter { isIn(week, $0.schedule, edition) }
        var best: [String: Int] = [:]
        for item in fitting { best[item.key.lowercased()] = max(best[item.key.lowercased()] ?? 0, rank(item)) }
        return fitting.filter { rank($0) == best[$0.key.lowercased()] }
    }

    private func isIn(_ week: Int, _ schedule: ItemSchedule, _ edition: Edition) -> Bool {
        if let weeks = schedule.weeks, !weeks.contains(week) { return false }
        if let key = schedule.phase { return edition.phases[key.lowercased()]?.weeks.contains(week) ?? false }
        return true
    }

    /// What is written for a day, each key once; of two fitting rows the later one counts.
    private func written(_ day: DayKey, number: Int, _ pools: inout Pools) -> [ProgramItem] {
        let week = (number + 6) / 7, edition = edition(on: day)
        let pool = pools[[edition, week]] ?? self.pool(editions[edition], week: week)
        pools[[edition, week]] = pool
        var result: [ProgramItem] = [], slots: [String: Int] = [:]
        for item in pool where item.schedule.days.matches(day: day, programDay: number) {
            if let slot = slots[item.key.lowercased()] { result[slot] = item } else {
                slots[item.key.lowercased()] = result.count
                result.append(item)
            }
        }
        return result
    }

    private func version(_ key: String, _ pool: [ProgramItem], _ program: Program) -> ProgramItem? {
        pool.last { $0.key.lowercased() == key.lowercased() } ?? program.items.last { $0.key.lowercased() == key.lowercased() }
    }

    /// A move only brings along what really is on the day it comes from: written there, moved there, or brought there by a rule.
    private func isThere(_ key: String, _ day: DayKey, _ pools: inout Pools, _ seen: Set<DayKey> = []) -> Bool {
        guard let number = count.programDay(day), !seen.contains(day) else { return false }
        if written(day, number: number, &pools).contains(where: { $0.key.lowercased() == key }) { return true }
        for rule in program(on: day).rules {
            for action in rule.actions {
                switch action {
                case .move(let target, _): if version(key, [], program(on: day)).map(target.matches) == true { return true }
                case .add(let added), .replace(_, let added): if added.lowercased() == key { return true }
                default: break
                }
            }
        }
        return (arrivals[day] ?? []).contains { $0.key == key && isThere(key, $0.from, &pools, seen.union([day])) }
    }

    private func plan(_ day: DayKey, _ carried: inout [DayKey: [Entry]], _ pools: inout Pools) -> ProgramDay {
        let edition = edition(on: day), program = editions[edition].program
        // Before a longer edition came in, a program could have been over already.
        guard let number = count.programDay(day), number <= program.days ?? .max else { return empty(day) }
        let week = (number + 6) / 7
        let written = written(day, number: number, &pools)
        let pool = pools[[edition, week]] ?? []
        let marks = marks[day] ?? [:], choices = choices[day] ?? [:]
        var entries = written.map { Entry(item: $0) }
        func isPlanned(_ key: String) -> Bool { entries.contains { $0.item.key.lowercased() == key.lowercased() && !$0.state.isAway } }

        for arrival in arrivals[day] ?? [] where !isPlanned(arrival.key) {
            guard let item = version(arrival.key, pool, program), isThere(arrival.key, arrival.from, &pools) else { continue }
            entries.append(Entry(item: item, change: PlanChange(.movedFrom(arrival.from)), hops: Self.longestTrip))
        }
        for entry in carried.removeValue(forKey: day) ?? [] where !isPlanned(entry.item.key) { entries.append(entry) }
        for (key, action) in choices.sorted(by: { $0.key < $1.key }) where action == .add && !isPlanned(key) {
            if let item = version(key, pool, program) { entries.append(Entry(item: item, change: PlanChange(.added), isFixed: true)) }
        }
        // Done, but not planned (any more): the numbers changed after the fact, or the person did more.
        let replaced = Set(marks.values.flatMap(\.values).compactMap { $0.insteadOf?.lowercased() })
        entries.removeAll { replaced.contains($0.item.key.lowercased()) && marks[$0.item.key.lowercased()] == nil }
        for (key, slots) in marks.sorted(by: { $0.key < $1.key }) where !isPlanned(key) {
            // Ticked off this morning, gone from the file that came at noon: it stays done.
            func known(_ key: String) -> ProgramItem? { version(key, pool, program) ?? editions.reversed().lazy.compactMap { version(key, [], $0.program) }.first }
            guard let item = known(key) else { continue }
            let original = slots.values.compactMap(\.insteadOf).first.flatMap(known)
            entries.append(Entry(item: item, change: PlanChange(original.map { .insteadOf(key: $0.key, title: $0.title) } ?? .added), isFixed: true))
        }
        for index in entries.indices {
            let key = entries[index].item.key.lowercased()
            if marks[key] != nil { entries[index].isFixed = true; continue }
            switch choices[key] {
            case .keep?: entries[index].isFixed = true
            case .move(let to)?:
                entries[index].state = .moved(to: to)
                entries[index].change = PlanChange(.movedTo(to))
                entries[index].isFixed = true
            default: break
            }
        }

        let checked = applyRules(day, number: number, week: week, editions[edition], pool, &entries, &carried, &pools)
        let workoutEnd = plannedWorkoutEnd(day, entries)
        var items: [PlannedItem] = []
        for entry in entries { items += lines(entry, day, marks[entry.item.key.lowercased()] ?? [:], workoutEnd) }
        return ProgramDay(program: program.key, day: day, number: number, isPaused: false, phase: program.phase(inWeek: week), week: program.week(week),
                          items: ProgramDay.sorted(items), notes: checked.notes, missing: checked.missing)
    }

    private func applyRules(_ day: DayKey, number: Int, week: Int, _ edition: Edition, _ pool: [ProgramItem], _ entries: inout [Entry],
                            _ carried: inout [DayKey: [Entry]], _ pools: inout Pools) -> (notes: [ProgramDay.Note], missing: [MetricID]) {
        var notes: [ProgramDay.Note] = [], missing: [MetricID] = []
        let program = edition.program, rules = program.rules.filter { isIn(week, $0.schedule, edition) && $0.schedule.days.matches(day: day, programDay: number) }
        let isSick = values.modes[day] == .sick
        func leaveOutWorkouts() {
            for index in entries.indices where !entries[index].isFixed && entries[index].item.isStrenuous {
                entries[index].state = .leftOut
                entries[index].change = PlanChange(.leftOut, evidence: [.mode(.sick)])
                entries[index].isFixed = true
            }
        }
        // On a sick day the program's own rules for being sick come first. What they leave of the workouts is off:
        // exercise can wait until the person is well again. Everything else stays.
        let forSick = isSick ? rules.filter { $0.conditions.contains(.mode(.sick)) } : []
        for (position, rule) in (forSick + rules.filter { !forSick.contains($0) }).enumerated() {
            if isSick, position == forSick.count { leaveOutWorkouts() }
            let mayTrain = !isSick || position < forSick.count
            // Tomorrow's numbers don't exist yet, and today's say nothing about tomorrow.
            if day > today, rule.conditions.contains(where: { if case .metric = $0 { true } else { false } }) { continue }
            let evidence: [RuleEvidence]
            switch rule.check(on: day, values) {
            case .no: continue
            case .unknown(let metrics):
                for metric in metrics where !missing.contains(metric) { missing.append(metric) }
                continue
            case .applies(let found): evidence = found
            }
            func change(_ kind: PlanChange.Kind) -> PlanChange { PlanChange(kind, rule: rule.key, evidence: evidence, text: rule.text) }
            for action in rule.actions {
                switch action {
                case .note:
                    notes.append(ProgramDay.Note(rule: rule.key, text: rule.text, evidence: evidence))
                case .add(let key):
                    // Not even when it has just moved to another day: then it would be there twice.
                    guard !entries.contains(where: { $0.item.key.lowercased() == key.lowercased() }), let item = version(key, pool, program), mayTrain || !item.isStrenuous else { continue }
                    var entry = Entry(item: item, change: change(.added), isFixed: true)
                    if case .move(let to)? = choices[day]?[key.lowercased()] { (entry.state, entry.change) = (.moved(to: to), PlanChange(.movedTo(to))) }
                    entries.append(entry)
                case .replace(let target, _), .skip(let target), .shorten(let target, _), .move(let target, _), .shift(let target, _):
                    if case .replace(_, let key) = action, !mayTrain, version(key, pool, program)?.isStrenuous == true { continue }
                    for index in entries.indices where !entries[index].isFixed && entries[index].state == .open && target.matches(entries[index].item) {
                        apply(action, to: index, day, change, pool, program, &entries, &carried, &pools)
                        entries[index].isFixed = true
                    }
                }
            }
        }
        if isSick, forSick.count == rules.count { leaveOutWorkouts() }
        return (notes, missing)
    }

    private func apply(_ action: RuleAction, to index: Int, _ day: DayKey, _ change: (PlanChange.Kind) -> PlanChange, _ pool: [ProgramItem], _ program: Program,
                       _ entries: inout [Entry], _ carried: inout [DayKey: [Entry]], _ pools: inout Pools) {
        let item = entries[index].item
        func leaveOut() {
            entries[index].state = .leftOut
            entries[index].change = change(.leftOut)
        }
        switch action {
        case .replace(_, let key):
            guard var other = version(key, pool, program), other.key.lowercased() != item.key.lowercased() else { return }
            // The easy ride is on the plan already: then only the tempo ride falls away.
            if entries.contains(where: { $0.item.key.lowercased() == other.key.lowercased() && !$0.state.isAway }) { leaveOut(); return }
            if other.schedule.times.isEmpty { other.schedule.times = item.schedule.times }
            entries[index].item = other
            entries[index].change = change(.insteadOf(key: item.key, title: item.title))
        case .skip: leaveOut()
        case .shorten(_, let share):
            // One round or a timer of ten seconds can't get shorter. Then nothing is said about it either.
            guard let (shorter, real) = item.shortened(by: share) else { return }
            entries[index].item = shorter
            entries[index].change = change(.shortened(by: real))
        case .shift(_, let minutes):
            entries[index].shift = minutes
            entries[index].change = change(.shifted(minutes: minutes))
        case .move(_, let days):
            guard entries[index].hops < Self.longestTrip, let to = count.active(from: day + max(days, 1)), let number = count.programDay(to),
                  !written(to, number: number, &pools).contains(where: { $0.key.lowercased() == item.key.lowercased() }),
                  !(carried[to] ?? []).contains(where: { $0.item.key.lowercased() == item.key.lowercased() }) else { leaveOut(); return }
            carried[to, default: []].append(Entry(item: item, change: PlanChange(.movedFrom(day)), hops: entries[index].hops + 1))
            entries[index].state = .moved(to: to)
            entries[index].change = change(.movedTo(to))
        case .add, .note: break
        }
    }

    /// When the first workout of the day will be over, as long as the real end isn't known.
    private func plannedWorkoutEnd(_ day: DayKey, _ entries: [Entry]) -> Int? {
        guard clock.workoutEnds[day] == nil else { return nil }
        return entries.compactMap { entry -> Int? in
            guard entry.state == .open, entry.item.activity?.isWorkout == true, let time = entry.item.schedule.times.first, let start = clock.minute(time, on: day)
            else { return nil }
            return start + entry.shift + Int(((entry.item.plannedSeconds ?? 2_700) / 60).rounded())
        }.min()
    }

    private func lines(_ entry: Entry, _ day: DayKey, _ marks: [Int: DoneMark], _ workoutEnd: Int?) -> [PlannedItem] {
        let times = entry.item.schedule.times.isEmpty ? [.anytime] : entry.item.schedule.times
        return times.enumerated().map { slot, time in
            var minute = clock.minute(time, on: day), waits = false
            if case .afterWorkout(let offset) = time, minute == nil {
                minute = workoutEnd.map { $0 + offset }
                waits = true
            }
            var state = entry.state
            let mark = marks[slot]
            if let mark {
                switch mark.state {
                case .skipped: state = .skipped
                case .partly: state = .partly
                case .done: state = (mark.count ?? Int.max) < (entry.item.count ?? 1) ? .partly : .done
                }
            }
            var isEnough = false
            if case .bed = time, entry.item.key == ProgramItem.lastCoffeeKey, let coffee = clock.lastCoffees[day] {
                switch coffee {
                case .until(let latest): minute = latest
                case .enough(let since): (minute, isEnough) = (since, true)
                }
            }
            return PlannedItem(item: entry.item, program: program.key, day: day, slot: slot, time: time, minute: minute.map { $0 + entry.shift },
                               waitsForWorkout: waits, state: state, change: entry.change, mark: mark, isEnough: isEnough)
        }
    }
}

public extension ProgramItem {
    /// The item that follows Hera's own time for the last coffee.
    static let lastCoffeeKey = "last-coffee"

    /// A workout. Breathing, stretching and an evening routine are sessions too, but nobody needs a rest day from them.
    var isTraining: Bool { (kind == .session || kind == .test) && activity?.isWorkout == true }
}

extension ProgramItem {
    /// Not for sick days: workouts, sauna and cold.
    var isStrenuous: Bool { (kind == .session || kind == .test) && (activity?.isWorkout == true || activity == .sauna || activity == .cold) }
}
