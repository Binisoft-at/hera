import HeraBase
import HeraJournal

/// What the person chose in the menu for the kind of day, and for how long it is meant.
public struct DayModeChoice: Hashable, Sendable {
    public let mode: DayMode
    /// Being sick or travelling goes on until the person changes it. A rest day never does, and "normal" always ends the others.
    public let goesOn: Bool

    public init(_ mode: DayMode, onlyThisDay: Bool = false) {
        self.mode = mode
        goesOn = mode == .normal || (mode != .rest && !onlyThisDay)
    }

    /// "sick" for one day, "sick onwards" from this day on. The same words are in the store and in files. A bare "sick" always meant
    /// one day, so what was chosen before days could go on still means the same. nil = nothing was chosen.
    public init?(code: String) {
        let words = code.lowercased().split { !$0.isLetter }.map(String.init)
        let mode: DayMode? = switch words.first {
        case "normal": .normal
        case "rest", "ruhetag": .rest
        case "sick", "krank": .sick
        case "travel", "travelling", "traveling", "reise": .travel
        default: nil
        }
        guard let mode else { return nil }
        switch words.dropFirst().first {
        case nil, "day", "tag": self.init(mode, onlyThisDay: true)
        // Hera knows no rest that goes on, so the words are not understood instead of half understood.
        case "onwards" where mode != .rest: self.init(mode)
        default: return nil
        }
        guard words.count <= 2 else { return nil }
    }

    public var code: String { goesOn && mode != .normal ? mode.rawValue + " onwards" : mode.rawValue }

    /// "Sick, from this day on", for lists of past entries.
    public var text: String {
        if mode == .normal || mode == .rest { return mode.title }
        return mode.title + (goesOn ? tr(", from this day on", ", ab diesem Tag") : tr(", only this day", ", nur dieser Tag"))
    }

    /// Whether this answer to "Sick" on the same day says the opposite. `DayModes` lets the answer win, so whoever stores a newer
    /// choice has to replace it.
    public func isContradicted(by answer: JournalValue?) -> Bool {
        switch mode {
        case .sick: answer == .no
        case .normal: answer == .yes
        case .rest, .travel: false
        }
    }
}

extension JournalAnswer {
    /// What the person said about being sick on this day. nil = nothing: it is another question, it only repeats the kind of day,
    /// or it is a "no" copied from yesterday that nobody looked at.
    var isSick: Bool? {
        guard factorID == JournalCatalog.sickID, source != .automatic else { return nil }
        if value == .yes { return true }
        return value == .no && source != .copied ? false : nil
    }
}

/// Which kind of day every day is. Everything that asks for the kind of day asks here, so the pill on Home, the scores, the
/// programs, the journal and the files never disagree.
///
/// The last choice is carried forward to the days after it. A choice for one day lies on top of it, and an answer to the journal
/// question "Sick" counts for its day: "yes" makes that day a sick day, "no" ends a time of being sick.
public struct DayModes: Equatable, Sendable {
    /// After this many days without a choice Hera asks once whether it is still right.
    public static let asksAfter = 14

    private struct Stretch: Equatable, Sendable {
        var mode: DayMode
        var from: DayKey
        /// nil = still going on.
        var through: DayKey?
        /// When the person last said so.
        var confirmed: DayKey
    }

    /// Oldest first, without overlaps.
    private var stretches: [Stretch] = []
    /// Days that differ from the stretch around them.
    private var single: [DayKey: DayMode] = [:]

    public init() {}

    /// - Parameters:
    ///   - choices: what was chosen in the menu, by day. Days with only a check-in or a note have none.
    ///   - answers: the journal; only the answers to "Sick" matter.
    public init(choices: [DayKey: DayModeChoice], answers: [JournalAnswer] = []) {
        // Two devices can each have an answer for the same day. The one that counts in the journal counts here.
        var said: [DayKey: JournalAnswer] = [:]
        for answer in answers where answer.isSick != nil {
            if let known = said[answer.day], !answer.beats(known) { continue }
            said[answer.day] = answer
        }
        let sick = said.compactMapValues(\.isSick)
        for day in Set(choices.keys).union(sick.keys).sorted() {
            let choice = choices[day], isSick = sick[day]
            if let choice, choice.goesOn {
                if let last = stretches.indices.last, stretches[last].through == nil, stretches[last].mode == choice.mode {
                    stretches[last].confirmed = day
                } else {
                    end(before: day)
                    if choice.mode != .normal { stretches.append(Stretch(mode: choice.mode, from: day, confirmed: day)) }
                }
            }
            if isSick == false, open?.mode == .sick { end(before: day) }
            if let choice, !choice.goesOn, !(choice.mode == .sick && isSick == false) {
                single[day] = choice.mode
                // "Sick, only today" after days of being sick means that it ends with this day.
                if let last = stretches.indices.last, open?.mode == choice.mode { stretches[last].through = day }
            }
            if isSick == true {
                // "Yes" while being sick goes on says that it still does, so nobody has to be asked.
                if let last = stretches.indices.last, open?.mode == .sick {
                    stretches[last].confirmed = day
                } else if choice == nil || choice?.mode == .normal {
                    single[day] = .sick
                }
            }
        }
    }

    private var open: Stretch? { stretches.last.flatMap { $0.through == nil ? $0 : nil } }

    private mutating func end(before day: DayKey) {
        guard let last = stretches.indices.last, stretches[last].through == nil else { return }
        if stretches[last].from < day { stretches[last].through = day - 1 } else { stretches.removeLast() }
    }

    // MARK: Asking

    private func stretch(on day: DayKey) -> Stretch? {
        guard let known = stretches.last(where: { $0.from <= day }), known.through.map({ day <= $0 }) ?? true else { return nil }
        return known
    }

    public func mode(on day: DayKey) -> DayMode { single[day] ?? stretch(on: day)?.mode ?? .normal }

    /// The kind of day as a choice: whether it ends with the day or goes on.
    public func choice(on day: DayKey) -> DayModeChoice {
        if let mode = single[day] { return DayModeChoice(mode, onlyThisDay: true) }
        return DayModeChoice(stretch(on: day)?.mode ?? .normal)
    }

    /// Every day that isn't a normal one. Nothing is carried into the future: nobody knows tomorrow yet.
    public func marked(through today: DayKey) -> [DayKey: DayMode] {
        var result: [DayKey: DayMode] = [:]
        for stretch in stretches {
            for day in DayKey.range(stretch.from, min(stretch.through ?? today, today)) { result[day] = stretch.mode }
        }
        for (day, mode) in single where day <= today { result[day] = mode }
        return result
    }

    /// Being sick or travelling that nobody has confirmed for two weeks. nil = nothing to ask.
    public func question(on today: DayKey) -> DayMode? {
        guard single[today] == nil, let open, today - open.confirmed >= Self.asksAfter else { return nil }
        return open.mode
    }
}

// MARK: - Files

public extension DayModeChoice {
    /// The journal rows of a Hera file that hold the kind of day.
    static let fileKey = "dayMode"

    static func isKey(_ factor: String) -> Bool { factor.lowercased() == fileKey.lowercased() }
}
