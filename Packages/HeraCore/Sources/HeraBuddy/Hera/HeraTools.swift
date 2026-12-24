import Foundation
import HeraBase

/// A journal question, as far as the tool needs to know it. Built from the journal's catalogue.
public struct HeraJournalFactor: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case yesNo
        case number(unit: LocalText, max: Double)
        case scale(ClosedRange<Int>)
    }

    /// Goes to the model. For questions the owner invented, use a neutral code such as "own1".
    public var id: String
    public var name: LocalText
    public var kind: Kind
    /// The unit for exactly one: "1 Tasse", not "1 Tassen".
    public var one: LocalText?

    public init(id: String, name: LocalText, kind: Kind, one: LocalText? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.one = one
    }
}

/// Something a tool wants to write. It waits for the owner's tap.
public enum HeraChange: Equatable, Sendable {
    public struct Answer: Codable, Equatable, Sendable {
        public var factor: String
        /// Yes is 1 and no is 0.
        public var value: Double

        public init(factor: String, value: Double) {
            self.factor = factor
            self.value = value
        }
    }

    public struct Reminder: Codable, Equatable, Sendable {
        public var text: String
        public var time: ClockTime
        /// For a single reminder. nil when it repeats.
        public var day: DayKey?
        /// 1 = Monday. Empty for a single reminder.
        public var weekdays: [Int]

        public init(text: String, time: ClockTime, day: DayKey?, weekdays: [Int]) {
            self.text = text
            self.time = time
            self.day = day
            self.weekdays = weekdays
        }

        /// The day on which the clock shows `time` next: at 22:00 a reminder for 00:30 belongs to tomorrow.
        public static func nextDay(for time: ClockTime, after clock: ClockTime, on today: DayKey) -> DayKey { time > clock ? today : today + 1 }
    }

    case journal(day: DayKey, answers: [Answer])
    /// A Hera file. The programs module reads and checks it before the preview.
    case program(title: String, csv: String)
    case reminder(Reminder)

    /// Heading of the question to the owner.
    public var title: String {
        switch self {
        case .journal: tr("Add to your journal?", "Ins Journal eintragen?")
        case .program: tr("Add this program?", "Dieses Programm hinzufügen?")
        case .reminder: tr("Set this reminder?", "Diese Erinnerung stellen?")
        }
    }

    /// What it is, for the line that stays in the chat after the decision.
    public var name: String {
        switch self {
        case .journal: tr("Journal entry", "Eintrag im Journal")
        case .program: tr("Program", "Programm")
        case .reminder: tr("Reminder", "Erinnerung")
        }
    }

    /// Exactly what will be written, one line each.
    public func previewLines(factors: [HeraJournalFactor], today: DayKey) -> [String] {
        switch self {
        case .journal(let day, let answers):
            return [HeraFormat.relativeDay(day, today: today)] + answers.map { answer in
                guard let factor = factors.first(where: { $0.id == answer.factor }) else { return "\(answer.factor): \(HeraFormat.number(answer.value))" }
                let value = switch factor.kind {
                case .yesNo: answer.value == 0 ? tr("no", "nein") : tr("yes", "ja")
                case .number(let unit, _): BuddyFact.join(HeraFormat.number(answer.value, decimals: answer.value == answer.value.rounded() ? 0 : 1), (answer.value == 1 ? factor.one ?? unit : unit).text)
                case .scale(let range): tr("\(HeraFormat.number(answer.value)) of \(range.upperBound)", "\(HeraFormat.number(answer.value)) von \(range.upperBound)")
                }
                return "\(factor.name.text): \(value)"
            }
        case .program(let title, _): return [title]
        case .reminder(let reminder):
            let when = reminder.day.map { HeraFormat.relativeDay($0, today: today) }
                ?? (reminder.weekdays.count == 7 ? tr("Every day", "Jeden Tag") : reminder.weekdays.map(HeraFormat.shortWeekday).joined(separator: ", "))
            return [reminder.text, "\(when), \(reminder.time.text)"]
        }
    }
}

/// What a tool call wants, checked and typed.
public enum HeraToolRequest: Equatable, Sendable {
    /// Answer with `HeraTools.metricText`.
    case readMetric(callID: String, metric: MetricID, days: Int)
    /// Answer with `HeraTools.scoresText`.
    case readScores(callID: String, day: DayKey)
    /// Answer with `HeraTools.healthScoreText`.
    case readHealthScore(callID: String)
    case openScreen(callID: String, screen: BuddyScreen)
    /// Show it and wait. Only `confirmedByOwner()` makes it writable.
    case change(ProposedChange<HeraChange>)
    /// Not usable. Send this back, so the model can correct itself.
    case invalid(ToolResult)
}

/// The tools a model can use in Hera's chat.
public enum HeraTools {
    /// A year; longer series are for the charts.
    static let longestSeries = 365
    /// Most programs have a few thousand characters. More than this is a mistake (design choice).
    static let longestProgram = 120_000

    /// - Parameters:
    ///   - programGuide: how a Hera file is written, from the programs module. nil leaves the tool out.
    ///   - hidesHealthData: leaves out the tools that read values.
    public static func specs(factors: [HeraJournalFactor], programGuide: String?, hidesHealthData: Bool = false) -> [ToolSpec] {
        var tools: [ToolSpec] = []
        if !hidesHealthData {
            tools.append(ToolSpec(name: "get_metric", description: "Daily values of one metric with average, lowest and highest. Use it when the person asks about a period or a value that isn't in FACTS.", parameters: [
                ToolParameter("metric", .choice(MetricID.allCases.filter(\.canBeGoal).map(\.rawValue)), "Code of the metric"),
                ToolParameter("days", .integer, "Days back from today, 1 to \(longestSeries)"),
            ]))
            tools.append(ToolSpec(name: "get_scores", description: "All scores of one day with their biggest reasons.", parameters: [
                ToolParameter("day", .text, "The day as YYYY-MM-DD, not in the future"),
            ]))
            tools.append(ToolSpec(name: "get_health_score", description: "The Health Score of the last six weeks with Body, Mind and Soul, its parts, what is missing and the suggested steps.", parameters: []))
        }
        if !factors.isEmpty {
            tools.append(ToolSpec(name: "log_journal", description: "Prepares journal answers for one day. Only for what the person said themselves. The person confirms it in the app.", parameters: [
                ToolParameter("day", .text, "The day as YYYY-MM-DD, not in the future"),
                ToolParameter("answers", .list(.object([
                    ToolParameter("factor", .choice(factors.map(\.id)), "Code of the question. \(factorHelp(factors))"),
                    ToolParameter("value", .number, "Yes is 1, no is 0, otherwise the number"),
                ])), "At least one answer"),
            ]))
        }
        if let programGuide {
            tools.append(ToolSpec(name: "create_program", description: "Prepares a program such as a training plan or an evening routine. The person sees a preview and confirms it in the app. \(programGuide)", parameters: [
                ToolParameter("title", .text, "Short name of the program in the person's language"),
                ToolParameter("csv", .text, "The whole Hera file as CSV text, exactly in the described format"),
            ]))
        }
        tools.append(ToolSpec(name: "set_reminder", description: "Prepares a reminder. The person confirms it in the app. Not for medicines.", parameters: [
            ToolParameter("text", .text, "What to remind of, at most 80 characters, in the person's language"),
            ToolParameter("time", .text, "Time of day as HH:MM, 24 hours"),
            ToolParameter("day", .text, "One day as YYYY-MM-DD, or null for the next time the clock shows this time, or null when it repeats", mayBeNull: true),
            ToolParameter("weekdays", .list(.integer), "For a repeating reminder: 1 for Monday to 7 for Sunday. Otherwise an empty list"),
        ]))
        tools.append(ToolSpec(name: "open_screen", description: "Opens a screen of the app when the person asks to see it.", parameters: [
            ToolParameter("screen", .choice(BuddyScreen.hera.map(\.rawValue)), "Code of the screen"),
        ]))
        return tools
    }

    private static func factorHelp(_ factors: [HeraJournalFactor]) -> String {
        let special = factors.compactMap { factor -> String? in
            switch factor.kind {
            case .yesNo: nil
            case .number(let unit, _): "\(factor.id) in \(unit.en.isEmpty ? "times" : unit.en)"
            case .scale(let range): "\(factor.id) from \(range.lowerBound) to \(range.upperBound)"
            }
        }
        return special.isEmpty ? "All are yes or no." : "Not yes or no: \(special.joined(separator: ", "))."
    }

    // MARK: Reading a call

    /// Checks a call against its schema and turns it into something the app can act on.
    public static func request(from call: ToolCall, specs: [ToolSpec], factors: [HeraJournalFactor], context: BuddyContext) -> HeraToolRequest {
        if let raw = call.unreadableInput {
            // The form Anthropic's guide asks for when an input is no valid JSON.
            return .invalid(ToolResult(callID: call.id, text: JSONValue.object(["INVALID_JSON": .string(raw)]).text(), isError: true))
        }
        do {
            guard let spec = specs.first(where: { $0.name == call.name }) else { throw ToolInputError("There is no tool \(call.name)") }
            try spec.check(call.input)
            return try request(name: call.name, id: call.id, input: call.input, factors: factors, context: context)
        } catch {
            let message = (error as? ToolInputError)?.message ?? "The input is wrong"
            return .invalid(ToolResult(callID: call.id, text: message, isError: true))
        }
    }

    private static func request(name: String, id: String, input: JSONValue, factors: [HeraJournalFactor], context: BuddyContext) throws -> HeraToolRequest {
        func text(_ key: String, max: Int) throws -> String {
            let value = (input[key]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { throw ToolInputError("\(key) is empty") }
            guard value.count <= max else { throw ToolInputError("\(key) is longer than \(max) characters") }
            return value
        }
        func pastDay() throws -> DayKey {
            guard let day = DayKey(input["day"]?.string ?? "") else { throw ToolInputError("day must be YYYY-MM-DD") }
            guard day <= context.today else { throw ToolInputError("day is in the future; today is \(context.today.text)") }
            return day
        }
        switch name {
        case "get_metric":
            guard let metric = MetricID(rawValue: input["metric"]?.string ?? "") else { throw ToolInputError("There is no such metric") }
            guard let days = input["days"]?.int, (1...longestSeries).contains(days) else { throw ToolInputError("days must be 1 to \(longestSeries)") }
            return .readMetric(callID: id, metric: metric, days: days)
        case "get_scores": return .readScores(callID: id, day: try pastDay())
        case "get_health_score": return .readHealthScore(callID: id)
        case "log_journal":
            let day = try pastDay()
            var answers: [HeraChange.Answer] = []
            for item in input["answers"]?.array ?? [] {
                guard let factor = factors.first(where: { $0.id == item["factor"]?.string }), let value = item["value"]?.double, value.isFinite else {
                    throw ToolInputError("An answer has no known factor or no value")
                }
                try check(value, for: factor)
                // The last word on a question counts.
                answers.removeAll { $0.factor == factor.id }
                answers.append(HeraChange.Answer(factor: factor.id, value: value))
            }
            guard !answers.isEmpty else { throw ToolInputError("answers is empty") }
            return .change(ProposedChange(callID: id, change: .journal(day: day, answers: answers)))
        case "create_program":
            return .change(ProposedChange(callID: id, change: .program(title: try text("title", max: 80), csv: try text("csv", max: longestProgram))))
        case "set_reminder":
            guard let time = ClockTime(input["time"]?.string ?? "") else { throw ToolInputError("time must be HH:MM") }
            let weekdays = Array(Set((input["weekdays"]?.array ?? []).compactMap(\.int))).sorted()
            guard weekdays.allSatisfy((1...7).contains) else { throw ToolInputError("weekdays must be 1 to 7") }
            var day: DayKey?
            if let given = input["day"]?.string {
                guard weekdays.isEmpty else { throw ToolInputError("Give either day or weekdays") }
                guard let parsed = DayKey(given) else { throw ToolInputError("day must be YYYY-MM-DD") }
                guard (parsed, time) > (context.today, context.clock) else { throw ToolInputError("This time is over; now it is \(context.today.text) \(context.clock.text)") }
                day = parsed
            } else if weekdays.isEmpty {
                day = HeraChange.Reminder.nextDay(for: time, after: context.clock, on: context.today)
            }
            let what = try text("text", max: 80)
            guard refused(in: what).isEmpty else {
                throw ToolInputError("text must not name an illness or how much of a medicine or supplement to take. Leave the amount out, or tell the person to set this reminder themselves")
            }
            return .change(ProposedChange(callID: id, change: .reminder(.init(text: what, time: time, day: day, weekdays: weekdays))))
        case "open_screen":
            return .openScreen(callID: id, screen: BuddyScreen(rawValue: input["screen"]?.string ?? ""))
        default: throw ToolInputError("There is no tool \(name)")
        }
    }

    /// Passages that may not be in a text Claude writes into Hera. It comes back later as Hera's own words, so it may not say more than an answer.
    public static func refused(in text: String) -> [String] { WordingGuard.findings(in: text, kinds: [.dose, .diagnosis]).map(\.text) }

    private static func check(_ value: Double, for factor: HeraJournalFactor) throws {
        switch factor.kind {
        case .yesNo: guard value == 0 || value == 1 else { throw ToolInputError("\(factor.id) must be 1 or 0") }
        case .number(_, let max): guard value >= 0, value <= max else { throw ToolInputError("\(factor.id) must be 0 to \(HeraFormat.number(max))") }
        case .scale(let range): guard let whole = Int(exactly: value), range.contains(whole) else { throw ToolInputError("\(factor.id) must be \(range.lowerBound) to \(range.upperBound)") }
        }
    }

    // MARK: Results for the model

    /// Average, lowest, highest and the values themselves; by week when there are more than 60 days, to keep it short.
    public static func metricText(_ metric: MetricID, values: [DayKey: Double], days: Int, context: BuddyContext) -> String {
        context.speak {
            let days = min(max(days, 1), longestSeries)
            let known = context.day.lastDays(days).sorted().compactMap { day in values[day].flatMap { abs($0) < 1e9 ? (day: day, value: $0) : nil } }
            guard let average = Stats.mean(known.map(\.value)), let low = known.min(by: { $0.value < $1.value }), let high = known.max(by: { $0.value < $1.value }) else {
                return "No data for \(metric.rawValue) in the last \(days) days. Say that it is missing."
            }
            var lines = ["\(metric.rawValue), \(metric.title), last \(days) days, \(known.count) of them with data",
                         "average \(metric.text(average)), lowest \(metric.text(low.value)) on \(low.day), highest \(metric.text(high.value)) on \(high.day)"]
            if days <= 60 {
                lines += known.map { "\($0.day) \(metric.text($0.value))" }
            } else {
                lines += Dictionary(grouping: known) { $0.day.weekStart }.sorted { $0.key < $1.key }.compactMap { week, items in
                    Stats.mean(items.map(\.value)).map { "week of \(week): average \(metric.text($0))" }
                }
            }
            return lines.joined(separator: "\n")
        }
    }

    /// The scores of a day as fact lines, with the reasons of each.
    public static func scoresText(_ results: [ScoreResult], day: DayKey, context: BuddyContext, driverLabel: (String) -> LocalText? = { _ in nil }) -> String {
        context.speak {
            guard !results.isEmpty else { return "No scores for \(day). Say that they are missing." }
            return ([day.text] + results.flatMap { HeraFacts.score($0, day: day, driverLabel: driverLabel) }.map(FactSheet.line)).joined(separator: "\n")
        }
    }

    /// Everything the context knows about the Health Score, also what had no room in FACTS.
    public static func healthScoreText(_ context: BuddyContext) -> String {
        context.speak {
            let facts = context.facts.filter { $0.id.hasPrefix(HeraFactID.healthPrefix) }
            guard !facts.isEmpty else { return "There is no Health Score yet. Say that it is missing." }
            return ([context.day.text] + facts.map(FactSheet.line)).joined(separator: "\n")
        }
    }

    public static func opened(_ callID: String) -> ToolResult { ToolResult(callID: callID, text: "The screen is open.") }
}
