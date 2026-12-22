import Foundation
import HeraBase

/// What was answered. "Not answered" has no value here: it is a missing answer, never "no".
public enum JournalValue: Hashable, Sendable {
    case yes, no
    case amount(Double)
    case scale(Int)
    case time(ClockTime)
}

extension JournalValue: Codable {
    private enum Key: String, CodingKey { case kind, number, time }
    private enum Kind: String, Codable { case yes, no, amount, scale, time }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        switch try box.decode(Kind.self, forKey: .kind) {
        case .yes: self = .yes
        case .no: self = .no
        case .amount: self = .amount(try box.decode(Double.self, forKey: .number))
        case .scale: self = .scale(try box.decode(Int.self, forKey: .number))
        case .time: self = .time(try box.decode(ClockTime.self, forKey: .time))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Key.self)
        switch self {
        case .yes: try box.encode(Kind.yes, forKey: .kind)
        case .no: try box.encode(Kind.no, forKey: .kind)
        case .amount(let number):
            try box.encode(Kind.amount, forKey: .kind)
            try box.encode(number, forKey: .number)
        case .scale(let number):
            try box.encode(Kind.scale, forKey: .kind)
            try box.encode(number, forKey: .number)
        case .time(let time):
            try box.encode(Kind.time, forKey: .kind)
            try box.encode(time, forKey: .time)
        }
    }
}

public enum JournalSource: String, Codable, CaseIterable, Sendable {
    /// Entered or confirmed by the person.
    case manual
    /// Worked out from measured data.
    case automatic
    /// Taken over from yesterday and not looked at yet.
    case copied
    /// From another app's export: the person entered it there.
    case imported

    /// Which answer counts when a day has several. What the person said beats what was measured, and what was measured
    /// beats a copy nobody checked.
    var rank: Int {
        switch self {
        case .manual: 3
        case .imported: 2
        case .automatic: 1
        case .copied: 0
        }
    }

    /// How much a day counts in the statistics. A copied answer nobody looked at is right less often, and wrong answers hide
    /// real links; half weight is a design choice.
    var weight: Double { self == .copied ? 0.5 : 1 }
}

public struct JournalAnswer: Codable, Hashable, Identifiable, Sendable {
    public var day: DayKey
    public var factorID: String
    public var value: JournalValue
    public var source: JournalSource
    public var changedAt: Date

    public init(day: DayKey, factorID: String, value: JournalValue, source: JournalSource = .manual, changedAt: Date) {
        self.day = day
        self.factorID = factorID
        self.value = value
        self.source = source
        self.changedAt = changedAt
    }

    /// One measured and one personal answer per day and factor can exist next to each other, so an override can be undone.
    public var id: String { "\(day.text)|\(factorID)|\(source == .automatic ? "auto" : "own")" }

    /// Of two answers to the same question the stronger source counts, then the newer one (two devices, a repeated import).
    public func beats(_ other: JournalAnswer) -> Bool { (other.source.rank, other.changedAt) <= (source.rank, changedAt) }

    /// The person has seen a copied answer and left it as it is.
    public func confirmed(at date: Date) -> JournalAnswer {
        guard source == .copied else { return self }
        var copy = self
        copy.source = .manual
        copy.changedAt = date
        return copy
    }
}

public extension JournalFactor {
    /// The value as this factor can hold it: limits applied, kind checked. nil when it doesn't fit.
    func cleaned(_ value: JournalValue) -> JournalValue? {
        switch (answer, value) {
        case (.yesNo, .yes), (.yesNo, .no), (.time, .no), (.time, .time): value
        case (.amount, .no): .amount(0)
        case (.amount(_, _, _, let maximum, _), .amount(let number)):
            number.isFinite && number >= 0 ? .amount(min(number, maximum)) : nil
        case (.scale(let low, let high), .scale(let step)): (min(low, high)...max(low, high)).contains(step) ? value : nil
        default: nil
        }
    }

    /// The answer as a number for the statistics: yes 1, no 0, amounts and steps as they are, times in minutes with the day
    /// starting at 04:00, so 00:30 is later than 23:00. nil when the answer has no number.
    func number(_ value: JournalValue) -> Double? {
        switch cleaned(value) {
        case .yes: 1
        case .no: answer.isYesNo ? 0 : nil
        case .amount(let number): number
        case .scale(let step): Double(step)
        case .time(let time): Double(time.minutesOfJournalDay)
        case nil: nil
        }
    }

    /// "Yes", "2 drinks", "4 of 5", "12:30", "None". "–" without an answer.
    func text(_ value: JournalValue?) -> String {
        guard let value, let value = cleaned(value) else { return "–" }
        switch value {
        case .yes: return tr("Yes", "Ja")
        case .no: return answer.isYesNo ? tr("No", "Nein") : tr("None", "Keines")
        case .amount(let number):
            guard case .amount(let unit, _, _, _, _) = answer else { return HeraFormat.number(number) }
            return unit.text(number)
        case .scale(let step):
            guard case .scale(_, let high) = answer else { return "\(step)" }
            return tr("\(step) of \(high)", "\(step) von \(high)")
        case .time(let time): return time.text
        }
    }
}

extension ClockTime {
    /// 04:00, because almost nobody eats or drinks coffee around then.
    public static let journalDayEnd = 240

    /// The night ends the day, not midnight: 00:30 → 1,470.
    var minutesOfJournalDay: Int { minutes < Self.journalDayEnd ? minutes + 1_440 : minutes }
}

/// How far a journal day is filled in, for the week strip.
public struct JournalDayProgress: Equatable, Sendable {
    public var answered: Int
    public var asked: Int

    public init(answered: Int, asked: Int) {
        self.answered = answered
        self.asked = asked
    }

    public var isComplete: Bool { asked > 0 && answered >= asked }
}

/// All answers, ready to look up. Decides which answer counts when a day has a measured and a personal one.
public struct JournalBook: Sendable {
    private struct Entry: Sendable {
        var own: JournalAnswer?
        var automatic: JournalAnswer?

        var valid: JournalAnswer? {
            guard let own, let automatic else { return own ?? automatic }
            return own.source.rank > automatic.source.rank ? own : automatic
        }
    }

    private var entries: [String: [DayKey: Entry]] = [:]

    public init(_ answers: [JournalAnswer] = []) {
        for answer in answers { insert(answer) }
    }

    public mutating func insert(_ answer: JournalAnswer) {
        var entry = entries[answer.factorID]?[answer.day] ?? Entry()
        if answer.source == .automatic {
            if entry.automatic.map({ $0.changedAt <= answer.changedAt }) ?? true { entry.automatic = answer }
        } else if let own = entry.own {
            if answer.beats(own) { entry.own = answer }
        } else {
            entry.own = answer
        }
        entries[answer.factorID, default: [:]][answer.day] = entry
    }

    /// The answer that counts.
    public func answer(_ factorID: String, on day: DayKey) -> JournalAnswer? { entries[factorID]?[day]?.valid }
    /// What the person said (also copied or imported), even when the measured one counts.
    public func ownAnswer(_ factorID: String, on day: DayKey) -> JournalAnswer? { entries[factorID]?[day]?.own }
    public func automaticAnswer(_ factorID: String, on day: DayKey) -> JournalAnswer? { entries[factorID]?[day]?.automatic }

    /// Answered questions of a day. Automatic factors are not asked, so they don't count.
    public func progress(on day: DayKey, factors: [JournalFactor]) -> JournalDayProgress {
        let asked = factors.filter { !$0.isAutomatic }
        return JournalDayProgress(answered: asked.count { answer($0.id, on: day) != nil }, asked: asked.count)
    }

    /// Mean of the answered morning questions (energy, body, mood; 1…5), the check-in that Recovery reads.
    public func checkIn(on day: DayKey) -> Double? {
        Stats.mean(JournalCatalog.checkIn.compactMap { factor in
            answer(factor.id, on: day).flatMap { factor.number($0.value) }
        })
    }

    /// "Copy entries from yesterday": yes/no answers only, because amounts and moods change every day. Skips what already has
    /// an answer and everything that is measured. The new answers are marked as copied until the person has seen them.
    /// "Sick" is never copied: it changes the plan and the scores, so nobody gets it without having said so.
    public func copyFromYesterday(to day: DayKey, factors: [JournalFactor], now: Date) -> [JournalAnswer] {
        factors.compactMap { factor in
            guard factor.answer.isYesNo, !factor.isAutomatic, factor.id != JournalCatalog.sickID, answer(factor.id, on: day) == nil,
                  let yesterday = ownAnswer(factor.id, on: day - 1), factor.number(yesterday.value) != nil else { return nil }
            return JournalAnswer(day: day, factorID: factor.id, value: yesterday.value, source: .copied, changedAt: now)
        }
    }
}
