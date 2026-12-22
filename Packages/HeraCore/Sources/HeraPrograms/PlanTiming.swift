import Foundation
import HeraBase

/// Weeks of a program: "3", "1-4", "2/4/6". No WeekSet means every week.
public struct WeekSet: TextCoded {
    public let ranges: [ClosedRange<Int>]
    /// Two years. A longer program is a typing mistake.
    public static let longest = 104

    public init?(_ ranges: [ClosedRange<Int>]) {
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        guard let last = sorted.map(\.upperBound).max(), let first = sorted.first, first.lowerBound >= 1, last <= Self.longest else { return nil }
        var merged: [ClosedRange<Int>] = []
        for range in sorted {
            if let previous = merged.last, range.lowerBound <= previous.upperBound + 1 {
                merged[merged.count - 1] = previous.lowerBound...max(previous.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        self.ranges = merged
    }

    public init?(code: String) {
        guard let ranges = PlanRanges.parse(code, words: ["weeks", "week", "wochen", "woche", "w", "kw"]) else { return nil }
        self.init(ranges)
    }

    public var code: String { PlanRanges.code(ranges) }
    public func contains(_ week: Int) -> Bool { ranges.contains { $0.contains(week) } }
    public var last: Int { ranges.last?.upperBound ?? 1 }
    public var count: Int { ranges.reduce(0) { $0 + $1.count } }
}

/// Lists of numbers and ranges: "1-4/6", "1–4, 6", "1 to 4 and 6".
enum PlanRanges {
    static func parse(_ text: String, words: [String]) -> [ClosedRange<Int>]? {
        var t = text.lowercased()
        // "3+" means "from week 3 on", not week 3. The end has to be written.
        guard t.range(of: #"\+\s*($|[/;,])"#, options: .regularExpression) == nil else { return nil }
        for word in words where t.contains(word) { t = t.replacingOccurrences(of: word, with: " ") }
        for (from, to) in [("–", "-"), ("—", "-"), (" to ", "-"), (" bis ", "-"), (" and ", "/"), (" und ", "/"), ("&", "/"), ("+", "/")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        t = t.replacingOccurrences(of: " - ", with: "-")
        var result: [ClosedRange<Int>] = []
        for part in t.split(whereSeparator: { "/;,| ".contains($0) }) {
            let ends = part.split(separator: "-", omittingEmptySubsequences: false).map { Int($0.trimmingCharacters(in: .whitespaces)) }
            switch ends.count {
            case 1: if let a = ends[0] { result.append(a...a) } else { return nil }
            case 2: if let a = ends[0], let b = ends[1], a <= b { result.append(a...b) } else { return nil }
            default: return nil
            }
            // More parts than any real plan has.
            if result.count > 200 { return nil }
        }
        return result.isEmpty ? nil : result
    }

    static func code(_ ranges: [ClosedRange<Int>]) -> String {
        ranges.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)-\($0.upperBound)" }.joined(separator: "/")
    }
}

/// On which days something is planned.
public enum DayRule: TextCoded {
    case daily
    /// 1 = Monday … 7 = Sunday.
    case weekdays(Set<Int>)
    /// Every n days, first on program day `from`.
    case every(days: Int, from: Int)
    /// Program days, 1 = the first day.
    case programDays([ClosedRange<Int>])
    case dates([DayKey])
    /// Only when a rule adds it or the person starts it.
    case onDemand

    public init?(code: String) {
        guard let parsed = Self.parse(code) else { return nil }
        self = parsed.rule
    }

    /// `spread` is the number of times a week when the text only said "3 times a week" and Hera chose the weekdays.
    static func parse(_ raw: String) -> (rule: DayRule, spread: Int?)? {
        let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
        let word = PlanWords.squeeze(text)
        switch word {
        case "daily", "everyday", "alldays", "all", "taeglich", "jedentag", "alletage": return (.daily, nil)
        case "weekdays", "workdays", "weekday", "werktags", "werktage", "wochentags", "arbeitstage": return (.weekdays(Set(1...5)), nil)
        case "weekend", "weekends", "wochenende", "wochenenden": return (.weekdays([6, 7]), nil)
        case "ondemand", "never", "asneeded", "manual", "optional", "none", "beibedarf", "nie", "aufabruf": return (.onDemand, nil)
        case "everyotherday", "everysecondday", "jedenzweitentag": return (.every(days: 2, from: 1), nil)
        case "weekly", "onceaweek", "woechentlich", "einmalprowoche": return (.weekdays([1]), 1)
        default: break
        }
        let numbers = Self.numbers(text), words = text.split { !$0.isLetter }.map(String.init)
        // "every 2 weeks on monday" and "every 2nd tuesday" are nothing Hera can plan.
        if word.hasPrefix("every") || word.hasPrefix("alle") || word.hasPrefix("jede"), let step = numbers.first,
           words.contains(where: ["day", "days", "tag", "tage", "tagen"].contains), !words.contains(where: { Self.weekday($0) != nil || $0.hasPrefix("week") || $0.hasPrefix("woche") }) {
            let from = numbers.count > 1 ? numbers[1] : 1
            guard (1...180).contains(step), (1...WeekSet.longest * 7).contains(from) else { return nil }
            return (step == 1 ? .daily : .every(days: step, from: from), nil)
        }
        // "3x/week", "3 times per week", "3 mal pro Woche"
        if word.contains("week") || word.contains("woche"), let times = numbers.first, numbers.count == 1,
           !words.contains(where: ["two", "other", "second", "zwei", "zweite", "zweiten", "month", "monat"].contains),
           word.contains("x") || word.contains("time") || word.contains("mal") || word.contains("per") || word.contains("pro") {
            guard let days = Self.spread(times) else { return nil }
            return (days.count == 7 ? .daily : .weekdays(days), times)
        }
        if word.hasPrefix("day") || word.hasPrefix("tag") || word.hasPrefix("programday") {
            guard let ranges = PlanRanges.parse(text, words: ["program", "days", "day", "tage", "tag"]),
                  ranges.allSatisfy({ $0.lowerBound >= 1 && $0.upperBound <= WeekSet.longest * 7 }) else { return nil }
            return (.programDays(ranges.sorted { $0.lowerBound < $1.lowerBound }), nil)
        }
        let parts = text.split(whereSeparator: { ";,|/ &+".contains($0) }).map(String.init)
            .filter { !["and", "und", "every", "each", "on", "jeden", "am"].contains($0) }
        guard !parts.isEmpty, parts.count <= 400 else { return nil }
        let days = parts.compactMap { PlanDate.parse($0) }
        if days.count == parts.count { return (.dates(Array(Set(days)).sorted()), nil) }
        var weekdays: Set<Int> = []
        for part in parts {
            let ends = part.replacingOccurrences(of: "–", with: "-").split(separator: "-").map { Self.weekday(String($0)) }
            if ends.count == 1, let day = ends[0] {
                weekdays.insert(day)
            } else if ends.count == 2, let first = ends[0], let last = ends[1] {
                var day = first
                weekdays.insert(day)
                while day != last { day = day % 7 + 1; weekdays.insert(day) }
            } else {
                return nil
            }
        }
        return (weekdays.count == 7 ? .daily : .weekdays(weekdays), nil)
    }

    private static func numbers(_ text: String) -> [Int] {
        text.split { !$0.isASCII || !$0.isNumber }.compactMap { Int($0) }
    }

    /// Weekdays with even gaps, so hard days don't follow each other.
    static func spread(_ times: Int) -> Set<Int>? {
        switch times {
        case 1: [1]
        case 2: [1, 4]
        case 3: [1, 3, 5]
        case 4: [1, 2, 4, 6]
        case 5: [1, 2, 3, 4, 5]
        case 6: [1, 2, 3, 4, 5, 6]
        case 7: [1, 2, 3, 4, 5, 6, 7]
        default: nil
        }
    }

    static func weekday(_ text: String) -> Int? {
        switch PlanWords.squeeze(text) {
        case "mon", "monday", "mondays", "mo", "montag", "montags": 1
        case "tue", "tues", "tuesday", "tuesdays", "tu", "di", "dienstag", "dienstags": 2
        case "wed", "weds", "wednesday", "wednesdays", "we", "mi", "mittwoch", "mittwochs": 3
        case "thu", "thur", "thurs", "thursday", "thursdays", "th", "do", "donnerstag", "donnerstags": 4
        case "fri", "friday", "fridays", "fr", "freitag", "freitags": 5
        case "sat", "saturday", "saturdays", "sa", "samstag", "samstags", "sonnabend": 6
        case "sun", "sunday", "sundays", "su", "so", "sonntag", "sonntags": 7
        default: nil
        }
    }

    private static let names = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    public var code: String {
        switch self {
        case .daily: "daily"
        case .weekdays(let days): days.sorted().filter { (1...7).contains($0) }.map { Self.names[$0 - 1] }.joined(separator: ";")
        case .every(let days, let from): from == 1 ? "every \(days) days" : "every \(days) days from day \(from)"
        case .programDays(let ranges): "day " + PlanRanges.code(ranges)
        case .dates(let days): days.map(\.text).joined(separator: ";")
        case .onDemand: "on demand"
        }
    }

    /// - Parameter programDay: 1 = first day; paused days are not counted.
    public func matches(day: DayKey, programDay: Int) -> Bool {
        switch self {
        case .daily: true
        case .weekdays(let days): days.contains(day.weekday)
        case .every(let step, let from): step > 0 && programDay >= from && (programDay - from) % step == 0
        case .programDays(let ranges): ranges.contains { $0.contains(programDay) }
        case .dates(let days): days.contains(day)
        case .onDemand: false
        }
    }

    public var title: String {
        switch self {
        case .daily: tr("Every day", "Jeden Tag")
        case .weekdays(let days):
            switch days {
            case [1, 2, 3, 4, 5]: tr("Weekdays", "Montag bis Freitag")
            case [6, 7]: tr("Weekend", "Wochenende")
            default: days.sorted().map { HeraFormat.shortWeekday($0) }.joined(separator: ", ")
            }
        case .every(let days, _): tr("Every \(days) days", "Alle \(days) Tage")
        case .programDays(let ranges):
            tr("Day \(PlanRanges.code(ranges).replacingOccurrences(of: "/", with: ", "))",
               "Tag \(PlanRanges.code(ranges).replacingOccurrences(of: "/", with: ", "))")
        case .dates(let days): days.map { HeraFormat.day($0) }.joined(separator: ", ")
        case .onDemand: tr("When you need it", "Bei Bedarf")
        }
    }
}

public enum PlanDayPart: String, Codable, CaseIterable, Sendable {
    case morning, noon, afternoon, evening

    public var title: String {
        switch self {
        case .morning: tr("Morning", "Morgen")
        case .noon: tr("Midday", "Mittag")
        case .afternoon: tr("Afternoon", "Nachmittag")
        case .evening: tr("Evening", "Abend")
        }
    }
}

/// When on the day. Offsets are minutes, negative = before.
public enum TimeRule: TextCoded {
    case anytime
    case clock(ClockTime)
    case part(PlanDayPart)
    case wake(Int)
    case bed(Int)
    case afterWorkout(Int)

    public init?(code: String) {
        let text = code.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "–", with: "-")
        let word = PlanWords.squeeze(text)
        switch word {
        case "any", "anytime", "allday", "jederzeit", "egal", "ganztags": self = .anytime; return
        case "morning", "am", "breakfast", "withbreakfast", "morgen", "morgens", "frueh", "fruehstueck", "zumfruehstueck", "inthemorning":
            self = .part(.morning); return
        case "noon", "midday", "lunch", "withlunch", "mittag", "mittags", "mittagessen", "zummittagessen", "atlunch": self = .part(.noon); return
        case "afternoon", "nachmittag", "nachmittags": self = .part(.afternoon); return
        case "evening", "dinner", "withdinner", "abend", "abends", "abendessen", "zumabendessen", "intheevening": self = .part(.evening); return
        default: break
        }
        if let clock = Self.clockTime(text) { self = .clock(clock); return }
        // Whole words, or "bei Bedarf" would be a bedtime.
        let words = Set(text.replacingOccurrences(of: "get up", with: "getup").replacingOccurrences(of: "getting up", with: "getup").split { !$0.isLetter }.map(String.init))
        var anchors: [(words: Set<String>, make: (Int) -> TimeRule)] = []
        anchors.append((["wake", "wakeup", "waking", "awake", "getup", "aufstehen", "aufwachen"], TimeRule.wake))
        anchors.append((["bed", "bedtime", "sleep", "sleeping", "schlafen", "schlafengehen", "zubettgehen", "bett"], TimeRule.bed))
        anchors.append((["workout", "workouts", "training", "exercise", "exercising", "session"], TimeRule.afterWorkout))
        for anchor in anchors where !anchor.words.isDisjoint(with: words) {
            // "2-3 hours before bed": which one is meant?
            guard text.range(of: #"\d\s*[a-z]*\s*(-|to|or|bis|oder)\s*\d"#, options: .regularExpression) == nil, let offset = Self.offset(text) else { return nil }
            let rule = anchor.make(offset)
            // Nobody can plan "before" or "during the workout": Hera only knows when one has ended.
            if case .afterWorkout(let minutes) = rule, minutes < 0 || words.isDisjoint(with: ["after", "post", "nach"]) || !words.isDisjoint(with: Self.before) { return nil }
            self = rule
            return
        }
        return nil
    }

    private static let before: Set<String> = ["before", "pre", "prior", "during", "vor", "vorm", "bevor", "während", "waehrend"]

    private static func clockTime(_ text: String) -> ClockTime? {
        var t = text
        for word in ["uhr", "at", "um", "h"] where t.hasSuffix(word) || t.hasPrefix(word + " ") {
            t = t.replacingOccurrences(of: word, with: "").trimmingCharacters(in: .whitespaces)
        }
        let afternoon = t.hasSuffix("pm"), forenoon = t.hasSuffix("am")
        if afternoon || forenoon { t = String(t.dropLast(2)).trimmingCharacters(in: .whitespaces) }
        if t.contains("."), !t.contains(":") { t = t.replacingOccurrences(of: ".", with: ":") }
        let onlyHour = Int(t).map { (0...24).contains($0) } ?? false
        if onlyHour, afternoon || forenoon || text != t { t += ":00" }
        guard let time = ClockTime(t) else { return nil }
        if afternoon, time.minutes < 720 { return ClockTime(minutes: time.minutes + 720) }
        if forenoon, time.minutes >= 720 { return ClockTime(minutes: time.minutes - 720) }
        return time
    }

    /// "wake+30", "bed - 1h", "60 min before bed", "an hour before bed", "30 minutes after waking"; 0 when no length is given.
    private static func offset(_ text: String) -> Int? {
        let isBefore = text.split { !$0.isLetter }.contains { before.contains(String($0)) }
        guard let first = text.firstIndex(where: { $0.isASCII && $0.isNumber }) else {
            for (words, minutes) in [("half (an )?hour|halbe\\w* stunde", 30), ("(an|one|eine|einer) (hour|stunde)", 60)] where text.range(of: "\\b(" + words + ")\\b", options: .regularExpression) != nil {
                return isBefore ? -minutes : minutes
            }
            // "Two hours before bed" is a length as well, but none that is read here.
            return ["hour", "minute", "stunde"].contains(where: text.contains) ? nil : 0
        }
        var end = first
        var amount = ""
        while end < text.endIndex, text[end].isNumber || text[end].isLetter || ":. ,".contains(text[end]) {
            amount.append(text[end])
            end = text.index(after: end)
        }
        // "60 min before bed": the time ends at the first word that is not a unit.
        var tokens: [String] = []
        for token in amount.split(separator: " ").map(String.init) {
            guard tokens.isEmpty || PlanDuration.parse("1" + token, bare: .minutes) != nil || token.first?.isNumber == true else { break }
            tokens.append(token)
        }
        // "wake+1:30" means an hour and a half here, not 90 seconds.
        if tokens.count == 1, tokens[0].contains(":") { return ClockTime(tokens[0]).map { text[..<first].contains("-") ? -$0.minutes : $0.minutes } }
        guard let parsed = PlanDuration.parse(tokens.joined(separator: " "), bare: .minutes) else {
            return PlanNumber.parse(tokens.first ?? "") == 0 ? 0 : nil
        }
        let minutes = Int((parsed.seconds / 60).rounded())
        guard minutes <= 720 else { return nil }
        return text[..<first].contains("-") || isBefore ? -minutes : minutes
    }

    public var code: String {
        func signed(_ minutes: Int) -> String { minutes == 0 ? "" : minutes > 0 ? "+\(minutes)" : "\(minutes)" }
        switch self {
        case .anytime: return "anytime"
        case .clock(let time): return time.text
        case .part(let part): return part.rawValue
        case .wake(let offset): return "wake" + signed(offset)
        case .bed(let offset): return "bed" + signed(offset)
        case .afterWorkout(let offset): return "after workout" + signed(offset)
        }
    }

    public var title: String {
        func length(_ minutes: Int) -> String { PlanDuration.text(Double(abs(minutes)) * 60) }
        switch self {
        case .anytime: return tr("Any time", "Jederzeit")
        case .clock(let time): return time.text
        case .part(let part): return part.title
        case .wake(let m): return m == 0 ? tr("When you get up", "Beim Aufstehen")
            : m > 0 ? tr("\(length(m)) after waking up", "\(length(m)) nach dem Aufwachen") : tr("\(length(m)) before waking up", "\(length(m)) vor dem Aufwachen")
        case .bed(let m): return m == 0 ? tr("At bedtime", "Beim Schlafengehen")
            : m > 0 ? tr("\(length(m)) after bedtime", "\(length(m)) nach dem Schlafengehen") : tr("\(length(m)) before bed", "\(length(m)) vor dem Schlafengehen")
        case .afterWorkout(let m): return m == 0 ? tr("After your workout", "Nach dem Training")
            : tr("\(length(m)) after your workout", "\(length(m)) nach dem Training")
        }
    }
}

/// When a program begins once the person starts it.
public enum StartRule: TextCoded {
    case today, tomorrow
    /// The next such weekday, today included. 1 = Monday.
    case weekday(Int)
    case date(DayKey)

    public init?(code: String) {
        switch PlanWords.squeeze(code) {
        case "today", "now", "immediately", "heute", "sofort": self = .today; return
        case "tomorrow", "morgen": self = .tomorrow; return
        default: break
        }
        if let day = PlanDate.parse(code) { self = .date(day); return }
        let words = code.lowercased().split(separator: " ").map(String.init).filter { !["next", "on", "am", "nächsten", "nächster"].contains($0) }
        guard words.count == 1, let day = DayRule.weekday(words[0]) else { return nil }
        self = .weekday(day)
    }

    public var code: String {
        switch self {
        case .today: "today"
        case .tomorrow: "tomorrow"
        case .weekday(let day): ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"][min(max(day, 1), 7) - 1]
        case .date(let day): day.text
        }
    }

    /// The day to suggest. A date that has passed becomes the next day with the same weekday, so the week keeps its shape.
    public func firstDay(from today: DayKey) -> DayKey {
        func next(_ weekday: Int) -> DayKey { today + ((weekday - today.weekday) % 7 + 7) % 7 }
        switch self {
        case .today: return today
        case .tomorrow: return today + 1
        case .weekday(let day): return next(min(max(day, 1), 7))
        case .date(let day): return day >= today ? day : next(day.weekday)
        }
    }
}

/// Dates as other programs write them.
enum PlanDate {
    /// 1900 to 2100. A date outside is a typing mistake.
    private static let sensible = DayKey(year: 1900, month: 1, day: 1)...DayKey(year: 2100, month: 12, day: 31)

    /// "2027-03-01", "01.03.2027", "1/3/2027" is refused because it means two different days.
    static func parse(_ text: String) -> DayKey? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.count <= 40 else { return nil }
        let datePart = String(t.prefix { $0 != "T" && $0 != " " })
        if let day = DayKey(datePart) { return sensible.contains(day) ? day : nil }
        let german = datePart.split(separator: ".", omittingEmptySubsequences: true).map { Int($0) }
        guard datePart.contains("."), german.count == 3, let d = german[0], let m = german[1], let y = german[2] else { return nil }
        let year = y < 100 ? 2_000 + y : y
        guard (1900...2100).contains(year), (1...12).contains(m), (1...31).contains(d) else { return nil }
        return DayKey(String(format: "%04d-%02d-%02d", year, m, d))
    }

    /// The clock time behind a date: "2027-03-01T07:40" or "2027-03-01 07:40".
    static func time(_ text: String) -> ClockTime? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let split = t.firstIndex(where: { $0 == "T" || $0 == " " }) else { return nil }
        return ClockTime(String(t[t.index(after: split)...].prefix(5)))
    }
}
