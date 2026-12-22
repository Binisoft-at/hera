import Foundation
import HeraBase

/// When something in a program is planned: which weeks, which days, at what times.
public struct ItemSchedule: Codable, Hashable, Sendable {
    /// nil = every week.
    public var weeks: WeekSet?
    /// Key of a phase; the item is planned only in that phase's weeks.
    public var phase: String?
    public var days: DayRule
    /// Several entries = several times a day. Empty = any time.
    public var times: [TimeRule]

    public init(weeks: WeekSet? = nil, phase: String? = nil, days: DayRule = .daily, times: [TimeRule] = []) {
        self.weeks = weeks
        self.phase = phase
        self.days = days
        self.times = times
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weeks = c.optional(.weeks)
        phase = c.optional(.phase)
        days = c.value(.days, .daily)
        times = c.list(.times)
    }

    var timesCode: String { times.map(\.code).joined(separator: ";") }
}

/// What is heard: script, voice and sounds. Empty fields fall back to the program, then to the app's setting.
public struct GuideSettings: Codable, Hashable, Sendable {
    /// Script with [pause 5s], [count 10] and so on. On a session it is the introduction.
    public var say: String
    public var voice: VoiceChoice?
    public var style: VoiceStyle?
    public var sound: BackgroundSound?
    public var bell: BellRule?

    public init(say: String = "", voice: VoiceChoice? = nil, style: VoiceStyle? = nil, sound: BackgroundSound? = nil, bell: BellRule? = nil) {
        self.say = say
        self.voice = voice
        self.style = style
        self.sound = sound
        self.bell = bell
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        say = c.value(.say, "")
        voice = c.optional(.voice)
        style = c.optional(.style)
        sound = c.optional(.sound)
        bell = c.optional(.bell)
    }

    public var isEmpty: Bool { self == GuideSettings() }
}

/// One step of a session.
public struct ProgramStep: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    public var kind: StepKind
    public var title: String
    public var text: String
    public var seconds: Double?
    /// Repetitions, or breaths for `breathe` without a time.
    public var count: Int?
    /// Neighbouring steps with the same group letter are repeated together.
    public var group: String
    /// Rounds of the group, set on its first step.
    public var rounds: Int?
    public var breath: BreathPattern?
    public var intensity: Intensity?
    /// What `measure` asks for.
    public var metric: MetricID?
    /// Answers to choose from; empty = free text.
    public var options: [String]
    public var guide: GuideSettings

    public var id: String { key }

    public init(key: String, kind: StepKind, title: String = "", text: String = "", seconds: Double? = nil, count: Int? = nil, group: String = "",
                rounds: Int? = nil, breath: BreathPattern? = nil, intensity: Intensity? = nil, metric: MetricID? = nil, options: [String] = [],
                guide: GuideSettings = GuideSettings()) {
        self.key = key
        self.kind = kind
        self.title = title
        self.text = text
        self.seconds = seconds
        self.count = count
        self.group = group
        self.rounds = rounds
        self.breath = breath
        self.intensity = intensity
        self.metric = metric
        self.options = options
        self.guide = guide
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.value(.key, "")
        kind = c.value(.kind, .instruction)
        title = c.value(.title, "")
        text = c.value(.text, "")
        seconds = c.optional(.seconds)
        count = c.optional(.count)
        group = c.value(.group, "")
        rounds = c.optional(.rounds)
        breath = c.optional(.breath)
        intensity = c.optional(.intensity)
        metric = c.optional(.metric)
        options = c.value(.options, [])
        guide = c.value(.guide, GuideSettings())
    }
}

/// Anything a program puts on a day: a session, a habit, a supplement, a reminder, a reading card or a test.
/// One type for all, because rules, times, done marks and progress treat them alike.
public struct ProgramItem: Codable, Hashable, Identifiable, Sendable {
    /// Stable. Several items may share a key when they are versions for different weeks.
    public var key: String
    public var kind: ItemKind
    public var title: String
    public var text: String
    public var schedule: ItemSchedule
    /// Sessions only.
    public var activity: SessionKind?
    public var seconds: Double?
    public var intensity: Intensity?
    /// An offer: not counted when it is left out.
    public var isOptional: Bool
    public var steps: [ProgramStep]
    public var guide: GuideSettings
    /// Supplements: how much, in the author's words. Hera never calculates or suggests an amount.
    public var amount: String
    /// Habits: how often on that day.
    public var count: Int?
    /// Tests: what is measured, and what counts as reached.
    public var metric: MetricID?
    public var goal: ValueGoal?
    /// A web address or the name of another Binisoft app.
    public var link: String
    /// Source or remark of the author.
    public var note: String

    public init(key: String, kind: ItemKind, title: String, text: String = "", schedule: ItemSchedule = ItemSchedule(), activity: SessionKind? = nil,
                seconds: Double? = nil, intensity: Intensity? = nil, isOptional: Bool = false, steps: [ProgramStep] = [],
                guide: GuideSettings = GuideSettings(), amount: String = "", count: Int? = nil, metric: MetricID? = nil, goal: ValueGoal? = nil,
                link: String = "", note: String = "") {
        self.key = key
        self.kind = kind
        self.title = title
        self.text = text
        self.schedule = schedule
        self.activity = activity
        self.seconds = seconds
        self.intensity = intensity
        self.isOptional = isOptional
        self.steps = steps
        self.guide = guide
        self.amount = amount
        self.count = count
        self.metric = metric
        self.goal = goal
        self.link = link
        self.note = note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        kind = try c.decode(ItemKind.self, forKey: .kind)
        title = c.value(.title, "")
        text = c.value(.text, "")
        schedule = c.value(.schedule, ItemSchedule())
        activity = c.optional(.activity)
        seconds = c.optional(.seconds)
        intensity = c.optional(.intensity)
        isOptional = c.value(.isOptional, false)
        steps = c.list(.steps)
        guide = c.value(.guide, GuideSettings())
        amount = c.value(.amount, "")
        count = c.optional(.count)
        metric = c.optional(.metric)
        goal = c.optional(.goal)
        link = c.value(.link, "")
        note = c.value(.note, "")
    }

    /// Unique inside a program: the key plus the weeks and days it is for.
    public var id: String { [key, schedule.weeks?.code ?? "", schedule.phase ?? "", schedule.days.code].joined(separator: "|") }

    public var isHard: Bool { intensity?.isHard ?? steps.contains { $0.intensity?.isHard ?? false } }
    public var counts: Bool { kind.counts && !isOptional }
    public var symbol: String { kind == .session ? activity?.symbol ?? kind.symbol : kind.symbol }

    /// The app that is made for this session ("george" for strength training).
    public var partner: PartnerApp? { PartnerApp(rawValue: link.lowercased()) }

    /// Planned length: as written, otherwise the sum of the steps.
    public var plannedSeconds: Double? {
        if let seconds { return seconds }
        let total = RunStep.steps(of: self).reduce(0) { $0 + $1.estimatedSeconds }
        return steps.isEmpty && guide.say.isEmpty ? nil : total
    }
}

public struct ProgramPhase: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    public var title: String
    public var text: String
    public var weeks: WeekSet

    public var id: String { key }

    public init(key: String, title: String, text: String = "", weeks: WeekSet) {
        self.key = key
        self.title = title
        self.text = text
        self.weeks = weeks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        title = c.value(.title, "")
        text = c.value(.text, "")
        weeks = try c.decode(WeekSet.self, forKey: .weeks)
    }
}

/// What is special about a week: an easy week, a test week, a sentence to start with.
public struct ProgramWeek: Codable, Hashable, Identifiable, Sendable {
    public var weeks: WeekSet
    public var kind: WeekKind
    public var title: String
    public var text: String

    public var id: String { weeks.code }

    public init(weeks: WeekSet, kind: WeekKind = .normal, title: String = "", text: String = "") {
        self.weeks = weeks
        self.kind = kind
        self.title = title
        self.text = text
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weeks = try c.decode(WeekSet.self, forKey: .weeks)
        kind = c.value(.kind, .normal)
        title = c.value(.title, "")
        text = c.value(.text, "")
    }
}

public struct ProgramTarget: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    public var title: String
    public var text: String
    public var metric: MetricID
    public var goal: ValueGoal
    public var period: TargetPeriod
    /// On how many days of the week a daily target should be met. nil = on every day.
    public var daysPerWeek: Int?
    public var weeks: WeekSet?
    public var phase: String?

    public var id: String { key }

    public init(key: String, title: String = "", text: String = "", metric: MetricID, goal: ValueGoal, period: TargetPeriod = .day,
                daysPerWeek: Int? = nil, weeks: WeekSet? = nil, phase: String? = nil) {
        self.key = key
        self.title = title
        self.text = text
        self.metric = metric
        self.goal = goal
        self.period = period
        self.daysPerWeek = daysPerWeek
        self.weeks = weeks
        self.phase = phase
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        title = c.value(.title, "")
        text = c.value(.text, "")
        metric = try c.decode(MetricID.self, forKey: .metric)
        goal = try c.decode(ValueGoal.self, forKey: .goal)
        period = c.value(.period, .day)
        daysPerWeek = c.optional(.daysPerWeek)
        weeks = c.optional(.weeks)
        phase = c.optional(.phase)
    }

    /// "Steps: at least 8,000 a day on 5 days a week".
    public var summary: String {
        let value = goal.text(metric)
        guard period == .day else { return "\(metric.title): \(value) " + tr("a week", "pro Woche") }
        // "at 23:00 a day" would read oddly.
        let perDay: String = if case .sum = metric.info.daily { tr(" a day", " am Tag") } else { "" }
        let days = daysPerWeek.map { $0 < 7 ? tr(", \($0) days a week", ", an \($0) Tagen pro Woche") : "" } ?? ""
        return "\(metric.title): \(value)\(perDay)\(days)"
    }
}

public struct Program: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    public var title: String
    public var summary: String
    public var goal: String
    public var author: String
    /// nil = open end.
    public var days: Int?
    public var start: StartRule
    /// "de" or "en": the language of the texts, for the voice.
    public var language: String
    public var guide: GuideSettings
    public var link: String
    public var note: String
    public var phases: [ProgramPhase]
    public var weeks: [ProgramWeek]
    public var items: [ProgramItem]
    public var targets: [ProgramTarget]
    public var rules: [ProgramRule]

    public var id: String { key }

    public init(key: String, title: String, summary: String = "", goal: String = "", author: String = "", days: Int? = nil, start: StartRule = .today,
                language: String = "", guide: GuideSettings = GuideSettings(), link: String = "", note: String = "", phases: [ProgramPhase] = [],
                weeks: [ProgramWeek] = [], items: [ProgramItem] = [], targets: [ProgramTarget] = [], rules: [ProgramRule] = []) {
        self.key = key
        self.title = title
        self.summary = summary
        self.goal = goal
        self.author = author
        self.days = days
        self.start = start
        self.language = language
        self.guide = guide
        self.link = link
        self.note = note
        self.phases = phases
        self.weeks = weeks
        self.items = items
        self.targets = targets
        self.rules = rules
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        title = c.value(.title, "")
        summary = c.value(.summary, "")
        goal = c.value(.goal, "")
        author = c.value(.author, "")
        days = c.optional(.days)
        start = c.value(.start, .today)
        language = c.value(.language, "")
        guide = c.value(.guide, GuideSettings())
        link = c.value(.link, "")
        note = c.value(.note, "")
        phases = c.list(.phases)
        weeks = c.list(.weeks)
        items = c.list(.items)
        targets = c.list(.targets)
        rules = c.list(.rules)
    }

    public func items(of kind: ItemKind) -> [ProgramItem] { items.filter { $0.kind == kind } }
    public func item(_ key: String) -> ProgramItem? { items.first { $0.key.lowercased() == key.lowercased() } }

    /// Number of program weeks, the last one maybe shorter.
    public var weekCount: Int? { days.map { ($0 + 6) / 7 } }

    public func phase(inWeek week: Int) -> ProgramPhase? { phases.first { $0.weeks.contains(week) } }
    public func week(_ week: Int) -> ProgramWeek? { weeks.first { $0.weeks.contains(week) } }
}

/// A number to reach by a day.
public struct GoalPlan: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    public var title: String
    public var text: String
    public var metric: MetricID
    /// Where it starts. nil = the value on the first day.
    public var from: Double?
    public var goal: ValueGoal
    public var by: DayKey?
    /// Program it belongs to, if any.
    public var program: String?

    public var id: String { key }

    public init(key: String, title: String = "", text: String = "", metric: MetricID, from: Double? = nil, goal: ValueGoal, by: DayKey? = nil,
                program: String? = nil) {
        self.key = key
        self.title = title
        self.text = text
        self.metric = metric
        self.from = from
        self.goal = goal
        self.by = by
        self.program = program
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        title = c.value(.title, "")
        text = c.value(.text, "")
        metric = try c.decode(MetricID.self, forKey: .metric)
        from = c.optional(.from)
        goal = try c.decode(ValueGoal.self, forKey: .goal)
        by = c.optional(.by)
        program = c.optional(.program)
    }
}

/// What is different on the days with the change. The same choices as in the journal's experiments.
public enum ExperimentChange: TextCoded {
    /// With the factor, or without it.
    case include, avoid
    case atLeast(Double), atMost(Double)
    /// For times: "no coffee after 12:00".
    case notAfter(ClockTime)

    /// "yes", "no", "<= 1", ">= 2", "by 12:00".
    public init?(code: String) {
        let text = code.trimmingCharacters(in: .whitespaces)
        switch PlanWords.squeeze(text) {
        case "yes", "ja", "with", "mit", "include", "true": self = .include; return
        case "no", "nein", "without", "ohne", "avoid", "never", "none", "false", "0": self = .avoid; return
        default: break
        }
        let head = text.prefix { !$0.isNumber }, rest = text.dropFirst(head.count).trimmingCharacters(in: .whitespaces)
        guard let comparison = Comparison.read(String(head)) else { return nil }
        if rest.contains(":"), case .clock(let time)? = TimeRule(code: rest) {
            guard comparison == .atMost || comparison == .below else { return nil }
            self = .notAfter(time)
            return
        }
        guard let number = PlanNumber.parse(rest), number >= 0 else { return nil }
        switch comparison {
        case .atLeast, .above: self = .atLeast(number)
        case .atMost, .below: self = .atMost(number)
        case .equal, .between: return nil
        }
    }

    public var code: String {
        switch self {
        case .include: "yes"
        case .avoid: "no"
        case .atLeast(let number): ">= " + PlanNumber.code(number)
        case .atMost(let number): "<= " + PlanNumber.code(number)
        case .notAfter(let time): "by " + time.text
        }
    }
}

/// A question the person wants to test on themselves. The journal runs it and works out the answer.
public struct ExperimentPlan: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    /// "Do I sleep better without coffee after noon?"
    public var question: String
    public var text: String
    /// Journal factor that is changed.
    public var factor: String
    public var change: ExperimentChange
    public var outcome: MetricID
    public var design: ExperimentDesign
    public var baselineDays: Int
    public var testDays: Int
    public var start: StartRule
    public var program: String?

    public var id: String { key }

    /// For the coin of `alternate`: the same days on every device.
    public var seed: UInt64 { StableHash.number([key, factor]) }

    public init(key: String, question: String, text: String = "", factor: String, change: ExperimentChange = .include, outcome: MetricID,
                design: ExperimentDesign = .beforeAfter, baselineDays: Int, testDays: Int, start: StartRule = .today, program: String? = nil) {
        self.key = key
        self.question = question
        self.text = text
        self.factor = factor
        self.change = change
        self.outcome = outcome
        self.design = design
        self.baselineDays = baselineDays
        self.testDays = testDays
        self.start = start
        self.program = program
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        question = c.value(.question, "")
        text = c.value(.text, "")
        factor = try c.decode(String.self, forKey: .factor)
        change = c.value(.change, .include)
        outcome = try c.decode(MetricID.self, forKey: .outcome)
        design = c.value(.design, .beforeAfter)
        baselineDays = c.value(.baselineDays, 14)
        testDays = c.value(.testDays, 14)
        start = c.value(.start, .today)
        program = c.optional(.program)
    }
}

/// A journal question defined by the file.
public struct FactorPlan: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    public var title: String
    public var text: String
    public var kind: FactorKind
    public var unit: String
    /// Ends of a scale.
    public var low: Double?
    public var high: Double?
    /// Asked about the evening and night instead of the day.
    public var isNight: Bool

    public var id: String { key }

    public init(key: String, title: String, text: String = "", kind: FactorKind = .toggle, unit: String = "", low: Double? = nil, high: Double? = nil,
                isNight: Bool = false) {
        self.key = key
        self.title = title
        self.text = text
        self.kind = kind
        self.unit = unit
        self.low = low
        self.high = high
        self.isNight = isNight
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        title = c.value(.title, "")
        text = c.value(.text, "")
        kind = c.value(.kind, .toggle)
        unit = c.value(.unit, "")
        low = c.optional(.low)
        high = c.optional(.high)
        isNight = c.value(.isNight, false)
    }
}

public struct MeasurementEntry: Codable, Hashable, Identifiable, Sendable {
    public var metric: MetricID
    public var day: DayKey
    public var time: ClockTime?
    /// In the metric's own unit.
    public var value: Double
    public var note: String

    public var id: String { [metric.rawValue, day.text, time?.text ?? ""].joined(separator: "|") }

    public init(metric: MetricID, day: DayKey, time: ClockTime? = nil, value: Double, note: String = "") {
        self.metric = metric
        self.day = day
        self.time = time
        self.value = value
        self.note = note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        metric = try c.decode(MetricID.self, forKey: .metric)
        day = try c.decode(DayKey.self, forKey: .day)
        time = c.optional(.time)
        value = try c.decode(Double.self, forKey: .value)
        note = c.value(.note, "")
    }
}

/// An answer in the journal: "yes", 2.5 or a word.
public enum PlanAnswer: TextCoded {
    case yes, no
    case number(Double)
    case word(String)

    public init?(code: String) {
        let text = code.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        // Digits stay numbers: "1" can be one drink.
        if let number = PlanNumber.parse(text) { self = .number(number); return }
        switch PlanWords.bool(text) {
        case true?: self = .yes
        case false?: self = .no
        case nil: self = .word(text)
        }
    }

    public var code: String {
        switch self {
        case .yes: "yes"
        case .no: "no"
        case .number(let number): PlanNumber.code(number)
        case .word(let word): word
        }
    }
}

public struct PlanJournalEntry: Codable, Hashable, Identifiable, Sendable {
    public var day: DayKey
    /// Empty for a free diary note.
    public var factor: String
    public var answer: PlanAnswer?
    public var text: String

    /// One answer per factor and day; several free notes on one day are different notes.
    public var id: String { [day.text, factor.isEmpty ? "note " + StableHash.hex([text]) : factor].joined(separator: "|") }

    public init(day: DayKey, factor: String = "", answer: PlanAnswer? = nil, text: String = "") {
        self.day = day
        self.factor = factor
        self.answer = answer
        self.text = text
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(DayKey.self, forKey: .day)
        factor = c.value(.factor, "")
        answer = c.optional(.answer)
        text = c.value(.text, "")
    }
}

/// A row Hera's programs don't interpret: lab values (for the labs module) and types this version doesn't know.
public struct RawRow: Codable, Hashable, Identifiable, Sendable {
    /// Type as written.
    public var type: String
    /// Column name → text, only filled cells.
    public var cells: [String: String]

    public init(type: String, cells: [String: String]) {
        self.type = type
        self.cells = cells
    }

    /// The same lab value of the same day counts as the same row. What makes a row of an unknown type the same is only
    /// clear with a key; without one every row that differs in anything stays.
    public var id: String {
        let names = ["key", "date", "time", "marker", "unit", "lab"]
        let parts = names.map { cells[$0] ?? "" }
        let isKnown = type.lowercased() == "lab" ? parts.contains { !$0.isEmpty } : !parts[0].isEmpty
        let known = isKnown ? parts : cells.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }
        return ([type] + known).map { PlanWords.squeeze($0) }.joined(separator: "|")
    }
}

/// Everything one Hera file can hold.
public struct HeraFile: Codable, Hashable, Sendable {
    public var programs: [Program]
    /// Sessions without a program: single audio guides and routines that can be started at any time.
    public var sessions: [ProgramItem]
    public var goals: [GoalPlan]
    public var experiments: [ExperimentPlan]
    public var factors: [FactorPlan]
    public var measurements: [MeasurementEntry]
    public var journal: [PlanJournalEntry]
    public var labs: [RawRow]
    /// Rows of a newer file format. Kept, exported again and readable after an update.
    public var unknown: [RawRow]

    public init(programs: [Program] = [], sessions: [ProgramItem] = [], goals: [GoalPlan] = [], experiments: [ExperimentPlan] = [],
                factors: [FactorPlan] = [], measurements: [MeasurementEntry] = [], journal: [PlanJournalEntry] = [], labs: [RawRow] = [],
                unknown: [RawRow] = []) {
        self.programs = programs
        self.sessions = sessions
        self.goals = goals
        self.experiments = experiments
        self.factors = factors
        self.measurements = measurements
        self.journal = journal
        self.labs = labs
        self.unknown = unknown
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        programs = c.list(.programs)
        sessions = c.list(.sessions)
        goals = c.list(.goals)
        experiments = c.list(.experiments)
        factors = c.list(.factors)
        measurements = c.list(.measurements)
        journal = c.list(.journal)
        labs = c.list(.labs)
        unknown = c.list(.unknown)
    }

    public var isEmpty: Bool { self == HeraFile() }
}
