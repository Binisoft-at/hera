import Foundation
import HeraBase
import HeraPrograms

/// What a program is mainly about, for the library. Worked out from its content, so imported programs find their place too.
public enum ProgramCategory: String, CaseIterable, Identifiable, Sendable {
    case endurance, strength, everyday, sleep, calm, nutrition

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .endurance: tr("Endurance", "Ausdauer")
        case .strength: tr("Strength", "Kraft")
        case .everyday: tr("Everyday life", "Alltag")
        case .sleep: tr("Sleep", "Schlaf")
        case .calm: tr("Calm", "Ruhe")
        case .nutrition: tr("Nutrition", "Ernährung")
        }
    }

    public var symbol: String {
        switch self {
        case .endurance: "figure.run"
        case .strength: "dumbbell.fill"
        case .everyday: "figure.walk"
        case .sleep: "moon.fill"
        case .calm: "wind"
        case .nutrition: "fork.knife"
        }
    }

    public init(_ program: Program) {
        var points: [ProgramCategory: Double] = [:]
        // Targets say best what a program wants to change.
        for metric in Set(program.targets.map(\.metric)) { if let category = Self.of(metric) { points[category, default: 0] += 3 } }
        // The same session in another week counts once.
        var seen: Set<String> = []
        for item in program.items where item.kind == .session || item.kind == .test {
            guard seen.insert(item.key.lowercased()).inserted, let category = Self.of(item) else { continue }
            points[category, default: 0] += item.schedule.days == .onDemand ? 0.5 : 2
        }
        self = Self.allCases.max { (points[$0] ?? 0, -$0.place) < (points[$1] ?? 0, -$1.place) }.flatMap { points[$0] == nil ? nil : $0 } ?? .everyday
    }

    private var place: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    private static func of(_ metric: MetricID) -> ProgramCategory? {
        switch metric {
        case .steps, .flights, .standHours, .distanceWalkRun, .activeEnergy, .totalEnergy: .everyday
        case .strengthMinutes, .hardSets, .liftedVolume, .muscularLoad, .muscularPoints, .leanMass: .strength
        case .sleepScore: .sleep
        case .stress: .calm
        case .nutrition, .weight, .bodyFat, .waist: .nutrition
        default:
            switch metric.info.group {
            case .activity, .load, .fitness: .endurance
            case .sleep: .sleep
            case .mind: .calm
            case .food: .nutrition
            case .scores, .signals, .body, .life: nil
            }
        }
    }

    private static func of(_ item: ProgramItem) -> ProgramCategory? {
        switch item.activity {
        case .activity(let kind)?:
            switch kind {
            case .walking: return .everyday
            case .stretching, .mobility, .yoga, .mindAndBody: return .calm
            default: return kind.isStrength ? .strength : .endurance
            }
        case .breathing?, .meditation?, .audio?: return .calm
        case .routine?:
            let isEvening = item.schedule.times.contains { time in
                switch time {
                case .bed, .part(.evening): true
                default: false
                }
            }
            return isEvening ? .sleep : .calm
        case .sauna?, .cold?: return .calm
        case .reading?, .measurement?, nil: return nil
        }
    }
}

public extension WeekSet {
    /// "Week 3", "Weeks 1–4, 6".
    var text: String {
        let list = ranges.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }.joined(separator: ", ")
        return count == 1 ? tr("Week \(list)", "Woche \(list)") : tr("Weeks \(list)", "Woche \(list)")
    }
}

public extension ItemSchedule {
    /// "Monday, Thursday · Morning", without the weeks.
    var dayText: String {
        ([days.title] + times.filter { $0 != .anytime }.map(\.title)).joined(separator: " · ")
    }

    /// The weeks it is limited to: "Weeks 1–4", or the name of the phase. nil = the whole program.
    func weekText(in program: Program) -> String? {
        if let weeks { return weeks.text }
        guard let phase else { return nil }
        return program.phases.first { $0.key.lowercased() == phase.lowercased() }?.title ?? phase
    }
}

// MARK: Rules in plain words

public extension ProgramRule {
    /// "Recovery below 34%", "You are sick".
    var whenText: String { conditions.map(\.plainText).joined(separator: tr(" and ", " und ")) }

    /// "“Mobility” instead of “Whole body”".
    func thenText(in program: Program) -> String {
        let parts = sharedShift(in: program).map { [$0] } ?? actions.map { $0.plainText(in: program) }
        guard let first = parts.first else { return "" }
        let sentence = ([first] + parts.dropFirst()).joined(separator: tr(", and ", ", und "))
        return sentence.prefix(1).uppercased() + sentence.dropFirst()
    }

    /// "“Dim the lights” and “Fall asleep calmly” start 30 min earlier": the same shift of several items is said once. nil for all other rules.
    private func sharedShift(in program: Program) -> String? {
        var titles: [String] = [], lengths: Set<Int> = []
        for action in actions {
            guard case .shift(.item(let key), let minutes) = action else { return nil }
            titles.append(tr("“\(program.item(key)?.title ?? key)”", "„\(program.item(key)?.title ?? key)“"))
            lengths.insert(minutes)
        }
        guard titles.count > 1, lengths.count == 1, let last = titles.last, let minutes = lengths.first else { return nil }
        let names = titles.dropLast().joined(separator: ", ") + tr(" and ", " und ") + last, length = PlanDuration.text(Double(abs(minutes)) * 60)
        return minutes < 0 ? tr("\(names) start \(length) earlier", "\(names) beginnen \(length) früher") : tr("\(names) start \(length) later", "\(names) beginnen \(length) später")
    }

    /// Only when the rule isn't checked every day of the program: "Weeks 3–5 · Monday".
    func limitText(in program: Program) -> String? {
        let parts = [schedule.weekText(in: program), schedule.days == .daily ? nil : schedule.days.title].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension RuleCondition {
    var plainText: String {
        switch self {
        case .mode(let mode):
            switch mode {
            case .sick: return tr("You are sick", "Du bist krank")
            case .travel: return tr("You are travelling", "Du bist auf Reisen")
            case .rest: return tr("You marked a rest day", "Du hast einen Ruhetag eingetragen")
            case .normal: return tr("A normal day", "Ein normaler Tag")
            }
        case .metric(let metric, let days, let goal):
            let value = goal.limitText(metric)
            if days > 1 { return tr("\(metric.title) \(value) on average over \(days) days", "\(metric.title) im Schnitt von \(days)\u{00A0}Tagen \(value)") }
            return RuleValues.usesYesterday(metric) ? tr("\(metric.title) \(value) yesterday", "\(metric.title) gestern \(value)") : "\(metric.title) \(value)"
        }
    }
}

extension ValueGoal {
    /// Like `text`, in the words people use for a limit: "below 34%".
    func limitText(_ metric: MetricID) -> String {
        if case .clock = metric.info.format { return text(metric) }
        switch comparison {
        case .below: return tr("below \(metric.text(value))", "unter \(metric.text(value))")
        case .above: return tr("above \(metric.text(value))", "über \(metric.text(value))")
        default: return text(metric)
        }
    }
}

extension RuleAction {
    func plainText(in program: Program) -> String {
        func name(_ key: String) -> String {
            let title = program.item(key)?.title ?? key
            return tr("“\(title)”", "„\(title)“")
        }
        switch self {
        case .replace(let target, let key): return tr("\(name(key)) instead of \(target.words(name).object)", "\(name(key)) statt \(target.words(name).object)")
        case .skip(let target):
            let words = target.words(name)
            return words.isPlural ? tr("\(words.subject) are off", "\(words.subject) fallen aus") : tr("\(words.subject) is off", "\(words.subject) fällt aus")
        case .shorten(let target, let share):
            let words = target.words(name), percent = HeraFormat.number(share * 100)
            return words.isPlural ? tr("\(words.subject) get \(percent)% shorter", "\(words.subject) werden \(percent)\u{00A0}% kürzer")
                : tr("\(words.subject) gets \(percent)% shorter", "\(words.subject) wird \(percent)\u{00A0}% kürzer")
        case .move(let target, let days):
            let words = target.words(name)
            let english = days == 1 ? "to the next day" : "\(days) days later", german = days == 1 ? "auf den nächsten Tag" : "um \(days) Tage nach hinten"
            return words.isPlural ? tr("\(words.subject) move \(english)", "\(words.subject) wandern \(german)")
                : tr("\(words.subject) moves \(english)", "\(words.subject) wandert \(german)")
        case .shift(let target, let minutes):
            let words = target.words(name), length = PlanDuration.text(Double(abs(minutes)) * 60)
            let english = minutes < 0 ? "earlier" : "later", german = minutes < 0 ? "früher" : "später"
            return words.isPlural ? tr("\(words.subject) start \(length) \(english)", "\(words.subject) beginnen \(length) \(german)")
                : tr("\(words.subject) starts \(length) \(english)", "\(words.subject) beginnt \(length) \(german)")
        case .add(let key): return tr("\(name(key)) is added", "\(name(key)) kommt dazu")
        case .note: return tr("Hera shows you a short note", "Hera zeigt dir einen kurzen Hinweis")
        }
    }
}

private extension RuleTarget {
    /// The target at the start of a sentence, after "instead of", and whether it needs a plural verb.
    func words(_ name: (String) -> String) -> (subject: String, object: String, isPlural: Bool) {
        switch self {
        case .item(let key): (name(key), name(key), false)
        case .hardSessions: (tr("hard sessions", "harte Einheiten"), tr("hard sessions", "harter Einheiten"), true)
        case .workouts: (tr("every workout", "jedes Training"), tr("every workout", "jedes Trainings"), false)
        case .sessions: (tr("every session", "jede Einheit"), tr("every session", "jeder Einheit"), false)
        case .everything: (tr("everything", "alles"), tr("everything", "allem"), false)
        }
    }
}
