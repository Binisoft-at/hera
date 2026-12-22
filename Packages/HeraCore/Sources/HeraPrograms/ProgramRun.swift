import Foundation
import HeraBase

/// What the person did with one planned item.
public struct DoneMark: Codable, Hashable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable { case done, partly, skipped }

    /// Key of the item.
    public var item: String
    public var day: DayKey
    /// 0 = first time of the day, 1 = second, …
    public var slot: Int
    public var state: State
    /// Habits with several times a day: how many are done.
    public var count: Int?
    /// Tests: the measured value.
    public var value: Double?
    /// Sessions: how long it really took.
    public var seconds: Double?
    /// Answers from the session, by answer key.
    public var answers: [String: String]
    public var at: Date?
    /// Key of the item this one stood in for on that day, so the original doesn't come back when the numbers change later.
    public var insteadOf: String?

    public var id: String { "\(day.text)|\(item)|\(slot)" }

    public init(item: String, day: DayKey, slot: Int = 0, state: State = .done, count: Int? = nil, value: Double? = nil, seconds: Double? = nil,
                answers: [String: String] = [:], at: Date? = nil, insteadOf: String? = nil) {
        self.item = item
        self.day = day
        self.slot = slot
        self.state = state
        self.count = count
        self.value = value
        self.seconds = seconds
        self.answers = answers
        self.at = at
        self.insteadOf = insteadOf
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        item = try c.decode(String.self, forKey: .item)
        day = try c.decode(DayKey.self, forKey: .day)
        slot = c.value(.slot, 0)
        state = c.value(.state, .done)
        count = c.optional(.count)
        value = c.optional(.value)
        seconds = c.optional(.seconds)
        answers = c.value(.answers, [:])
        at = c.optional(.at)
        insteadOf = c.optional(.insteadOf)
    }

    /// The slot for one more time on this day. Counting the entries would hit a taken one after another was deleted.
    public static func freeSlot(on day: DayKey, in marks: [DoneMark]) -> Int {
        (marks.filter { $0.day == day }.map(\.slot).max() ?? -1) + 1
    }
}

/// The person decides something for one day. A choice always beats a rule.
public struct DayChoice: Codable, Hashable, Sendable {
    public enum Action: TextCoded {
        /// Do it as planned, whatever the rules say.
        case keep
        case move(DayKey)
        /// Take an item into this day that isn't planned.
        case add

        public init?(code: String) {
            switch code {
            case "keep": self = .keep
            case "add": self = .add
            default:
                guard code.hasPrefix("move "), let day = DayKey(String(code.dropFirst(5))) else { return nil }
                self = .move(day)
            }
        }

        public var code: String {
            switch self {
            case .keep: "keep"
            case .add: "add"
            case .move(let day): "move \(day.text)"
            }
        }
    }

    public var item: String
    public var day: DayKey
    public var action: Action

    public init(item: String, day: DayKey, action: Action) {
        self.item = item
        self.day = day
        self.action = action
    }
}

/// Days on which the program stands still. The rest moves back by as many days.
public struct ProgramPause: Codable, Hashable, Sendable {
    public var from: DayKey
    /// Last paused day; nil = still paused.
    public var to: DayKey?
    /// sick, travel or rest.
    public var reason: DayMode

    public init(from: DayKey, to: DayKey? = nil, reason: DayMode = .rest) {
        self.from = from
        self.to = to
        self.reason = reason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        from = try c.decode(DayKey.self, forKey: .from)
        to = c.optional(.to)
        reason = c.value(.reason, .rest)
    }
}

/// A program as it was until a changed file took its place.
public struct EarlierProgram: Codable, Hashable, Sendable {
    public var program: Program
    /// Last day it counts for.
    public var until: DayKey

    public init(program: Program, until: DayKey) {
        self.program = program
        self.until = until
    }
}

/// A program the person has started: when it began, what was done, what was changed.
public struct ProgramRun: Codable, Hashable, Identifiable, Sendable {
    /// Key of the program.
    public var program: String
    public var start: DayKey
    public var pauses: [ProgramPause]
    public var marks: [DoneMark]
    public var choices: [DayChoice]
    /// Stopped before its end, on this day.
    public var ended: DayKey?
    /// What was planned on days before the program was changed. Without it, a new file would rewrite the weeks that are over.
    public var earlier: [EarlierProgram]

    /// The same program can be done again later.
    public var id: String { program + "@" + start.text }

    public init(program: String, start: DayKey, pauses: [ProgramPause] = [], marks: [DoneMark] = [], choices: [DayChoice] = [], ended: DayKey? = nil,
                earlier: [EarlierProgram] = []) {
        self.program = program
        self.start = start
        self.pauses = pauses
        self.marks = marks
        self.choices = choices
        self.ended = ended
        self.earlier = earlier
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        program = try c.decode(String.self, forKey: .program)
        start = try c.decode(DayKey.self, forKey: .start)
        pauses = c.list(.pauses)
        marks = c.list(.marks)
        choices = c.list(.choices)
        ended = c.optional(.ended)
        earlier = c.list(.earlier)
    }

    // MARK: Days

    /// Pauses as separate stretches of days after the start; an open one ends with `today`.
    private func stretches(today: DayKey) -> [ClosedRange<Int>] {
        let ranges = pauses.compactMap { pause -> ClosedRange<Int>? in
            let from = max(pause.from, start).number, to = (pause.to ?? max(today, pause.from)).number
            return from <= to ? from...to : nil
        }.sorted { $0.lowerBound < $1.lowerBound }
        var result: [ClosedRange<Int>] = []
        for range in ranges {
            if let last = result.last, range.lowerBound <= last.upperBound + 1 {
                result[result.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                result.append(range)
            }
        }
        return result
    }

    /// Answers day questions quickly, for many days in a row.
    struct DayCount {
        let start: DayKey
        let pauses: [ClosedRange<Int>]
        let ended: DayKey?
        let length: Int?

        func isPaused(_ day: DayKey) -> Bool { pauses.contains { $0.contains(day.number) } }

        /// 1 = the first day; nil before the start, on paused days, after the last day and after the person stopped.
        func programDay(_ day: DayKey) -> Int? {
            guard day >= start, !isPaused(day), ended.map({ day <= $0 }) ?? true else { return nil }
            let paused = pauses.reduce(0) { $0 + max(0, min($1.upperBound, day.number) - $1.lowerBound + 1) }
            let number = day - start + 1 - paused
            return length.map { number <= $0 } ?? true ? number : nil
        }

        /// nil = open end.
        var lastDay: DayKey? {
            guard let length else { return ended }
            var last = start + max(length, 1) - 1
            for pause in pauses where pause.lowerBound <= last.number { last = last + pause.count }
            return ended.map { min($0, last) } ?? last
        }

        /// The day itself, or the first one after a pause.
        func active(from day: DayKey) -> DayKey? {
            var day = max(day, start)
            for pause in pauses where pause.contains(day.number) { day = DayKey(number: pause.upperBound + 1) }
            return programDay(day) == nil ? nil : day
        }
    }

    func dayCount(_ program: Program, today: DayKey) -> DayCount {
        DayCount(start: start, pauses: stretches(today: today), ended: ended, length: program.days)
    }

    /// 1 = the first day. Paused days are not counted.
    public func programDay(on day: DayKey, of program: Program, today: DayKey) -> Int? { dayCount(program, today: today).programDay(day) }

    /// Last day of the program with all pauses so far; nil when it has no end.
    public func lastDay(of program: Program, today: DayKey) -> DayKey? { dayCount(program, today: today).lastDay }

    public enum Status: Equatable, Sendable {
        case upcoming(inDays: Int)
        case running(day: Int, week: Int)
        case paused(since: DayKey, reason: DayMode)
        case finished(on: DayKey)
        case stopped(on: DayKey)
    }

    public func status(of program: Program, today: DayKey) -> Status {
        if today < start { return .upcoming(inDays: start - today) }
        if let ended, today > ended { return .stopped(on: ended) }
        let count = dayCount(program, today: today)
        if let pause = pauses.last(where: { $0.from <= today && ($0.to ?? today) >= today }) { return .paused(since: pause.from, reason: pause.reason) }
        if let day = count.programDay(today) { return .running(day: day, week: (day + 6) / 7) }
        return .finished(on: count.lastDay ?? today)
    }

    // MARK: Changes

    /// Before a changed program takes the place of `old` on `day`: the days that are over keep what was planned.
    public mutating func keep(_ old: Program, before day: DayKey) {
        guard day > start, earlier.allSatisfy({ $0.until < day - 1 }) else { return }
        earlier.append(EarlierProgram(program: old, until: day - 1))
    }

    /// Pauses from `day` on. Days that were already done stay done.
    public mutating func pause(from day: DayKey, reason: DayMode) {
        guard !pauses.contains(where: { $0.to == nil }) else { return }
        pauses.append(ProgramPause(from: day, reason: reason))
    }

    /// Goes on with `day` as the next program day.
    public mutating func resume(on day: DayKey) {
        guard let index = pauses.lastIndex(where: { $0.to == nil }) else { return }
        // Resumed on the day it was paused: as if nothing had happened.
        if day <= pauses[index].from { pauses.remove(at: index) } else { pauses[index].to = day - 1 }
    }

    public mutating func set(_ mark: DoneMark) {
        clear(item: mark.item, day: mark.day, slot: mark.slot)
        marks.append(mark)
    }

    public mutating func clear(item: String, day: DayKey, slot: Int) {
        marks.removeAll { $0.day == day && $0.slot == slot && $0.item.lowercased() == item.lowercased() }
    }

    /// One choice per item and day; nil takes it back.
    public mutating func choose(_ action: DayChoice.Action?, item: String, day: DayKey) {
        choices.removeAll { $0.day == day && $0.item.lowercased() == item.lowercased() }
        if let action { choices.append(DayChoice(item: item, day: day, action: action)) }
    }
}
