import Foundation
import HeraBase

/// One half-sentence behind "if": "recovery < 34", "sleepBank < -5", "hrv avg7 < 40", "mode = sick".
public enum RuleCondition: TextCoded {
    /// `averageDays` 1 = the value itself, 7 = the average of the last seven days.
    case metric(MetricID, averageDays: Int, goal: ValueGoal)
    /// What the person told Hera about the day.
    case mode(DayMode)

    public init?(code: String) {
        guard case .success(let condition) = Self.read(code) else { return nil }
        self = condition
    }

    enum Failure: Error, Equatable { case noComparison, unknownMetric(String), value(String), unit(String), implausible(MetricID, String) }

    static func read(_ raw: String) -> Result<RuleCondition, Failure> {
        var text = " " + raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "−", with: "-") + " "
        for word in [" if ", " when ", " wenn ", " falls ", " the ", " your ", " my ", " yesterday ", " today ", " gestern ", " heute ", " last night ",
                     " letzte nacht ", " score "] {
            if let range = text.range(of: word, options: .caseInsensitive) { text.replaceSubrange(range, with: " ") }
        }
        // There is no "is not": read as "=", it would turn the rule around.
        guard !["!=", "≠", "<>", "=/="].contains(where: text.contains), let split = splitAtComparison(text) else { return .failure(.noComparison) }
        let left = split.left.trimmingCharacters(in: .whitespaces), right = split.right.trimmingCharacters(in: .whitespaces)
        let word = PlanWords.squeeze(left)
        if ["mode", "day", "daymode", "status", "tag", "modus"].contains(word) {
            guard split.comparison == .equal, let mode = Self.mode(right) else { return .failure(.value(right)) }
            return .success(.mode(mode))
        }
        let (name, days) = averaged(left)
        guard let metric = PlanMetric.find(name) else { return .failure(.unknownMetric(name)) }
        switch PlanMetric.value(right, metric: metric) {
        case .success(let value):
            let comparison = value.high == nil ? split.comparison : .between
            guard comparison != .between || value.high != nil else { return .failure(.value(right)) }
            return .success(.metric(metric, averageDays: days, goal: ValueGoal(comparison, value.low, upper: value.high)))
        case .failure(.unit(let unit)): return .failure(.unit(unit))
        case .failure(.implausible): return .failure(.implausible(metric, right))
        case .failure: return .failure(.value(right))
        }
    }

    private static func mode(_ text: String) -> DayMode? {
        switch PlanWords.squeeze(text) {
        case "sick", "ill", "krank": .sick
        case "travel", "travelling", "traveling", "reise", "unterwegs", "aufreisen": .travel
        case "rest", "restday", "ruhetag", "ruhe": .rest
        case "normal": .normal
        default: nil
        }
    }

    private static let phrases: [(String, Comparison)] = [
        ("<=", .atMost), (">=", .atLeast), ("≤", .atMost), ("≥", .atLeast), ("==", .equal), ("<", .below), (">", .above), ("=", .equal),
        (" is at least ", .atLeast), (" at least ", .atLeast), (" is at most ", .atMost), (" at most ", .atMost), (" is below ", .below),
        (" is under ", .below), (" is less than ", .below), (" is lower than ", .below), (" is above ", .above), (" is over ", .above),
        (" is more than ", .above), (" is higher than ", .above), (" is between ", .between), (" below ", .below), (" under ", .below),
        (" less than ", .below), (" lower than ", .below), (" above ", .above), (" over ", .above), (" more than ", .above), (" higher than ", .above),
        (" between ", .between), (" mindestens ", .atLeast), (" höchstens ", .atMost), (" ist unter ", .below), (" ist über ", .above),
        (" unter ", .below), (" über ", .above), (" zwischen ", .between), (" is ", .equal), (" ist ", .equal),
    ]

    private static func splitAtComparison(_ text: String) -> (left: String, comparison: Comparison, right: String)? {
        for (phrase, comparison) in phrases {
            guard let range = text.range(of: phrase, options: .caseInsensitive) else { continue }
            return (String(text[..<range.lowerBound]), comparison, String(text[range.upperBound...]))
        }
        return nil
    }

    /// "hrv avg7", "hrv (7d)", "7-day average hrv", "HRV im 7-Tage-Schnitt" → ("hrv", 7).
    private static func averaged(_ text: String) -> (String, Int) {
        var days = 1, isAverage = false
        var words: [String] = []
        for word in text.lowercased().split(whereSeparator: { " ()-".contains($0) }).map(String.init) {
            let digits = word.filter(\.isNumber), letters = PlanWords.squeeze(word).filter { !$0.isNumber }
            if ["avg", "average", "mean", "schnitt", "mittel", "durchschnitt"].contains(letters) {
                isAverage = true
                if let number = Int(digits) { days = number }
            } else if ["d", "day", "days", "tage", "tag"].contains(letters) {
                if let number = Int(digits) { days = number; isAverage = true }
            } else if letters.isEmpty, let number = Int(digits), text.lowercased().contains("day") || text.lowercased().contains("tag") || isAverage {
                days = number
                isAverage = true
            } else if !["im", "of", "over", "last"].contains(word) {
                words.append(word)
            }
        }
        // Between a week and three months: shorter is noise, longer isn't about today any more.
        return (words.joined(separator: " "), isAverage ? min(max(days == 1 ? 7 : days, 2), 90) : 1)
    }

    public var code: String {
        switch self {
        case .mode(let mode): return "mode = \(mode.rawValue)"
        case .metric(let metric, let days, let goal):
            let name = metric.rawValue + (days > 1 ? " avg\(days)" : "")
            if goal.comparison == .between, let upper = goal.upper {
                return "\(name) between \(PlanMetric.code(goal.value, metric)) and \(PlanMetric.code(upper, metric))"
            }
            return "\(name) \(goal.comparison.rawValue) \(PlanMetric.code(goal.value, metric))"
        }
    }

    /// Conditions joined by "and".
    static func list(_ text: String) -> [String] {
        var parts = [text]
        // The "and" of "between 7 and 8" stays.
        for separator in ["&&", " & ", ";", " and ", " AND ", " And ", " und ", " UND "] {
            parts = parts.flatMap { part -> [String] in
                let pieces = part.components(separatedBy: separator)
                var joined: [String] = []
                for piece in pieces {
                    if let last = joined.last, separator.lowercased().contains("nd"),
                       last.range(of: "between", options: .caseInsensitive) != nil || last.range(of: "zwischen", options: .caseInsensitive) != nil,
                       PlanWords.squeeze(piece).first?.isNumber == true, !last.contains(separator) {
                        joined[joined.count - 1] = last + separator + piece
                    } else {
                        joined.append(piece)
                    }
                }
                return joined
            }
        }
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// Which planned items a rule changes.
public enum RuleTarget: TextCoded {
    case item(String)
    /// Every session with a hard intensity.
    case hardSessions
    /// Every session that is a workout.
    case workouts
    case sessions
    case everything

    public init?(code: String) {
        let text = code.trimmingCharacters(in: CharacterSet(charactersIn: " \"'„“”»«.!"))
        var words = text.split(separator: " ").map(String.init)
        let fillers: Set<String> = ["the", "session", "workout", "item", "habit", "today's", "todays", "die", "der", "das", "den", "einheit", "training", "heutige"]
        switch PlanWords.squeeze(text) {
        case "hardsessions", "hardworkouts", "allhardsessions", "harteeinheiten", "alleharteneinheiten", "hartetrainings": self = .hardSessions; return
        case "workouts", "allworkouts", "allesporteinheiten", "trainings", "alletrainings", "alleworkouts": self = .workouts; return
        case "sessions", "allsessions", "einheiten", "alleeinheiten": self = .sessions; return
        case "everything", "all", "alles", "theday", "today": self = .everything; return
        default: break
        }
        while words.count > 1, fillers.contains(words[0].lowercased()) { words.removeFirst() }
        while words.count > 1, let last = words.last, ["session", "workout", "einheit"].contains(last.lowercased()) { words.removeLast() }
        let name = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " \"'„“”»«"))
        guard !name.isEmpty, name.count <= 120 else { return nil }
        self = .item(name)
    }

    public var code: String {
        switch self {
        case .item(let key): key
        case .hardSessions: "hard sessions"
        case .workouts: "workouts"
        case .sessions: "sessions"
        case .everything: "everything"
        }
    }

    func matches(_ item: ProgramItem) -> Bool {
        switch self {
        case .item(let key): item.key.lowercased() == key.lowercased()
        // A test can be a workout too: nobody should run a time trial on a bad day.
        case .hardSessions: (item.kind == .session || item.kind == .test) && item.isHard
        case .workouts: (item.kind == .session || item.kind == .test) && (item.activity?.isWorkout ?? false)
        case .sessions: item.kind == .session || item.kind == .test
        case .everything: item.kind != .card
        }
    }
}

/// What a rule does with the day.
public enum RuleAction: TextCoded {
    case replace(RuleTarget, with: String)
    case skip(RuleTarget)
    /// `by` is the share that is left out, 0.5 = half as long.
    case shorten(RuleTarget, by: Double)
    case move(RuleTarget, days: Int)
    /// Starts earlier (−) or later (+), in minutes.
    case shift(RuleTarget, minutes: Int)
    case add(String)
    /// Changes nothing, only shows the rule's text.
    case note

    public init?(code: String) {
        let text = code.trimmingCharacters(in: CharacterSet(charactersIn: " .!")).replacingOccurrences(of: "−", with: "-")
        let words = text.split(separator: " ").map(String.init)
        guard var verb = words.first?.lowercased() else { return nil }
        var rest = words.dropFirst().joined(separator: " ")
        if verb == "then" || verb == "dann" {
            guard let inner = RuleAction(code: rest) else { return nil }
            self = inner
            return
        }
        // "Tempo auslassen": in German the verb often comes last.
        if let last = words.last?.lowercased(), words.count > 1, Self.trailing.contains(last) {
            verb = last
            rest = words.dropLast().joined(separator: " ")
        }
        switch verb {
        case "replace", "swap", "ersetze", "ersetzen", "tausche":
            guard let parts = Self.cut(rest, [" with ", " by ", " for ", " durch ", " mit ", " gegen ", "->", "→"]),
                  let target = RuleTarget(code: parts.0), case .item(let other)? = RuleTarget(code: parts.1) else { return nil }
            self = .replace(target, with: other)
        case "skip", "cancel", "drop", "remove", "omit", "überspringe", "überspringen", "auslassen", "streiche", "streichen", "weglassen":
            guard let target = RuleTarget(code: rest) else { return nil }
            self = .skip(target)
        case "shorten", "reduce", "cut", "halve", "kürze", "kürzen", "verkürze", "verkürzen", "halbiere", "halbieren":
            if verb.hasPrefix("hal"), Self.percent(rest) == nil {
                guard let target = RuleTarget(code: rest) else { return nil }
                self = .shorten(target, by: 0.5)
                return
            }
            let remains = Self.cut(rest, [" to ", " auf "])
            guard let parts = remains ?? Self.cut(rest, [" by ", " um "]), let target = RuleTarget(code: parts.0),
                  let share = Self.percent(parts.1) else { return nil }
            let by = remains == nil ? share : 1 - share
            // Less than a tenth is not worth a message, more than nine tenths is a skipped session.
            guard by >= 0.1, by <= 0.9 else { return nil }
            self = .shorten(target, by: (by * 100).rounded() / 100)
        case "move", "postpone", "delay", "reschedule", "verschiebe", "verschieben":
            guard let parts = Self.cut(rest, [" to ", " by ", " auf ", " um "]) else {
                guard let target = RuleTarget(code: rest) else { return nil }
                self = .move(target, days: 1)
                return
            }
            guard let target = RuleTarget(code: parts.0) else { return nil }
            if let days = Self.days(parts.1) { self = .move(target, days: days); return }
            guard let minutes = Self.minutes(parts.1) else { return nil }
            self = .shift(target, minutes: minutes)
        case "shift", "start", "beginne", "starte":
            let parts = Self.cut(rest, [" by ", " um "])
            if let parts, let target = RuleTarget(code: parts.0), let minutes = Self.minutes(parts.1) {
                self = .shift(target, minutes: minutes)
                return
            }
            // "start wind-down 30 min earlier"
            guard let digit = rest.firstIndex(where: \.isNumber), let target = RuleTarget(code: String(rest[..<digit])),
                  let minutes = Self.minutes(String(rest[digit...])) else { return nil }
            self = .shift(target, minutes: minutes)
        case "add", "plan", "include", "füge", "ergänze", "hinzufügen":
            var name = rest
            for word in [" hinzu", " today", " heute"] where name.lowercased().hasSuffix(word) { name = String(name.dropLast(word.count)) }
            guard case .item(let key)? = RuleTarget(code: name) else { return nil }
            self = .add(key)
        case "note", "show", "message", "tell", "remind", "hinweis", "zeige", "info", "nothing":
            self = .note
        default:
            return nil
        }
    }

    private static let trailing: Set<String> = ["auslassen", "überspringen", "streichen", "weglassen", "kürzen", "verkürzen", "halbieren", "verschieben",
                                                "ersetzen", "hinzufügen"]

    private static func cut(_ text: String, _ separators: [String]) -> (String, String)? {
        for separator in separators {
            guard let range = text.range(of: separator, options: [.caseInsensitive, .backwards]) else { continue }
            let left = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces), right = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if !left.isEmpty, !right.isEmpty { return (left, right) }
        }
        return nil
    }

    /// "50%", "50 %", "50 percent", "half" → 0.5.
    private static func percent(_ text: String) -> Double? {
        let word = PlanWords.squeeze(text)
        if ["half", "haelfte", "diehaelfte"].contains(word) { return 0.5 }
        guard text.contains("%") || word.contains("percent") || word.contains("prozent"),
              let number = PlanNumber.parse(String(text.prefix { !$0.isLetter && $0 != "%" })), number > 0, number < 100 else { return nil }
        return number / 100
    }

    /// "tomorrow", "2 days", "one day later". A weekday or "the next rest day" is nothing Hera can move to.
    private static func days(_ text: String) -> Int? {
        guard !text.contains("-") else { return nil }
        let word = PlanWords.squeeze(text)
        if ["tomorrow", "morgen", "nextday", "thenextday", "dennaechstentag", "naechstentag"].contains(word) { return 1 }
        if ["thedayaftertomorrow", "dayaftertomorrow", "uebermorgen"].contains(word) { return 2 }
        for ending in ["dayslater", "daylater", "days", "day", "tagespaeter", "tagspaeter", "tagen", "tage", "tag"] where word.hasSuffix(ending) {
            let number = word.dropLast(ending.count)
            return ["a", "one", "ein", "einen"].contains(number) ? 1 : Int(number).flatMap { (1...6).contains($0) ? $0 : nil }
        }
        return nil
    }

    /// "-30m", "30 min earlier", "30 Minuten früher". Not "21:00", which would be a time of day.
    private static func minutes(_ text: String) -> Int? {
        let lower = text.lowercased()
        guard !lower.contains(":") else { return nil }
        let earlier = lower.contains("earlier") || lower.contains("früher") || lower.hasPrefix("-")
        var amount = lower
        for word in ["earlier", "later", "früher", "später", "-", "+"] { amount = amount.replacingOccurrences(of: word, with: "") }
        guard let parsed = PlanDuration.parse(amount.trimmingCharacters(in: .whitespaces), bare: .minutes) else { return nil }
        let minutes = Int((parsed.seconds / 60).rounded())
        guard (1...240).contains(minutes) else { return nil }
        return earlier ? -minutes : minutes
    }

    public var code: String {
        switch self {
        case .replace(let target, let key): "replace \(target.code) with \(key)"
        case .skip(let target): "skip \(target.code)"
        case .shorten(let target, let by): "shorten \(target.code) by \(PlanNumber.code((by * 100).rounded()))%"
        case .move(let target, let days): days == 1 ? "move \(target.code) to tomorrow" : "move \(target.code) by \(days) days"
        case .shift(let target, let minutes): "shift \(target.code) by \(minutes > 0 ? "+" : "-")\(abs(minutes))m"
        case .add(let key): "add \(key)"
        case .note: "note"
        }
    }

    /// The item keys this action mentions.
    var keys: [String] {
        func key(_ target: RuleTarget) -> [String] { if case .item(let key) = target { [key] } else { [] } }
        switch self {
        case .replace(let target, let other): return key(target) + [other]
        case .skip(let target), .shorten(let target, _), .move(let target, _), .shift(let target, _): return key(target)
        case .add(let other): return [other]
        case .note: return []
        }
    }

    /// The same action with every item name replaced, for example a title by its key.
    func renamed(_ name: (String) -> String) -> RuleAction {
        func target(_ target: RuleTarget) -> RuleTarget { if case .item(let key) = target { .item(name(key)) } else { target } }
        switch self {
        case .replace(let t, let other): return .replace(target(t), with: name(other))
        case .skip(let t): return .skip(target(t))
        case .shorten(let t, let by): return .shorten(target(t), by: by)
        case .move(let t, let days): return .move(target(t), days: days)
        case .shift(let t, let minutes): return .shift(target(t), minutes: minutes)
        case .add(let other): return .add(name(other))
        case .note: return .note
        }
    }
}

/// "If recovery is below 34, replace the tempo ride with the easy ride." Checked once per day.
public struct ProgramRule: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    /// What the author wants to tell the person when the rule applies. Optional.
    public var text: String
    /// All of them have to be true.
    public var conditions: [RuleCondition]
    public var actions: [RuleAction]
    /// The weeks and days on which the rule is checked.
    public var schedule: ItemSchedule

    public var id: String { key }

    public init(key: String, text: String = "", conditions: [RuleCondition], actions: [RuleAction], schedule: ItemSchedule = ItemSchedule()) {
        self.key = key
        self.text = text
        self.conditions = conditions
        self.actions = actions
        self.schedule = schedule
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        text = c.value(.text, "")
        // Strict: a rule that lost one of its conditions would apply too often.
        conditions = try c.decode([RuleCondition].self, forKey: .conditions)
        actions = c.list(.actions)
        schedule = c.value(.schedule, ItemSchedule())
    }
}

/// Reads the number a rule needs on a given day.
///
/// Rules are checked in the morning. Night and body values are the ones of that morning; everything that adds up
/// over a day (steps, strain, caffeine, …) is the finished day before. Otherwise "steps < 3000" would be true every morning.
public struct RuleValues: Sendable {
    public var metrics: [MetricID: [DayKey: Double]]
    public var modes: [DayKey: DayMode]

    public init(metrics: [MetricID: [DayKey: Double]] = [:], modes: [DayKey: DayMode] = [:]) {
        self.metrics = metrics
        self.modes = modes
    }

    /// True for values that are only complete when the day is over.
    public static func usesYesterday(_ metric: MetricID) -> Bool {
        switch metric {
        case .recovery, .sleepScore, .biologicalAge, .sleepStress, .nightNoise, .sleepingHeartRate: return false
        case .napMinutes: return true
        default:
            let info = metric.info
            if case .latest = info.daily { return false }
            return info.group != .signals && info.group != .sleep && info.group != .body
        }
    }

    /// A weight from last week still says something, a night from last week doesn't.
    static let latestIsGoodFor = 14

    public func value(_ metric: MetricID, on day: DayKey, averageDays: Int = 1) -> Double? {
        guard let series = metrics[metric] else { return nil }
        let last = Self.usesYesterday(metric) ? day - 1 : day
        if averageDays > 1 {
            let values = last.lastDays(averageDays).compactMap { series[$0] }.filter(\.isFinite)
            // Half of the days is the least that deserves the name average.
            return values.count * 2 >= averageDays ? Stats.mean(values) : nil
        }
        if case .latest = metric.info.daily {
            for back in 0..<Self.latestIsGoodFor { if let value = series[last - back], value.isFinite { return value } }
            return nil
        }
        return series[last].flatMap { $0.isFinite ? $0 : nil }
    }
}

/// The number that made a rule apply. Stored with the changed item, so the reason can still be shown later.
public enum RuleEvidence: Codable, Hashable, Sendable {
    case metric(MetricID, value: Double, averageDays: Int, goal: ValueGoal)
    case mode(DayMode)

    public var text: String {
        switch self {
        case .mode(let mode):
            switch mode {
            case .sick: return tr("You marked today as sick", "Du bist heute als krank eingetragen")
            case .travel: return tr("You are travelling today", "Du bist heute auf Reisen")
            case .rest: return tr("Today is a rest day", "Heute ist Ruhetag")
            case .normal: return tr("Today is a normal day", "Heute ist ein normaler Tag")
            }
        case .metric(let metric, let value, let days, _):
            let name = metric.title, number = metric.text(value)
            if days > 1 { return tr("\(name) was \(number) on average over \(days) days", "\(name): im Schnitt der letzten \(days) Tage \(number)") }
            return RuleValues.usesYesterday(metric) ? tr("\(name) was \(number) yesterday", "\(name): gestern \(number)")
                : tr("\(name) is \(number)", "\(name): \(number)")
        }
    }
}

extension ProgramRule {
    enum Outcome { case applies([RuleEvidence]), no, unknown([MetricID]) }

    func check(on day: DayKey, _ values: RuleValues) -> Outcome {
        var evidence: [RuleEvidence] = []
        var missing: [MetricID] = []
        for condition in conditions {
            switch condition {
            case .mode(let mode):
                guard values.modes[day] ?? .normal == mode else { return .no }
                evidence.append(.mode(mode))
            case .metric(let metric, let days, let goal):
                guard let value = values.value(metric, on: day, averageDays: days) else { missing.append(metric); continue }
                guard goal.isMet(by: value) else { return .no }
                evidence.append(.metric(metric, value: value, averageDays: days, goal: goal))
            }
        }
        if !missing.isEmpty { return .unknown(missing) }
        return evidence.isEmpty ? .no : .applies(evidence)
    }
}
