import Foundation
import HeraBase

/// Something the health engines want the owner to know, with the text they wrote for it. While there is one,
/// Hera suggests nothing that is hard. So it is for signals of the body, not for notes about the app.
public struct HeraAlert: Equatable, Sendable {
    /// Stable code, for example "bodySignals".
    public var id: String
    public var title: LocalText
    public var text: LocalText
    /// The day it began. As long as that stays the same, it comes up only once.
    public var day: DayKey
    /// May come up by itself outside quiet hours.
    public var isImportant: Bool

    public init(id: String, title: LocalText, text: LocalText, day: DayKey, isImportant: Bool = false) {
        self.id = id
        self.title = title
        self.text = text
        self.day = day
        self.isImportant = isImportant
    }
}

/// One thing on today's plan: a session of a program, a task, an appointment.
public struct HeraPlanItem: Equatable, Sendable {
    public var id: String
    public var title: String
    public var time: ClockTime?
    public var minutes: Double?
    public var isDone: Bool
    /// Hera can start it, with a timer and steps.
    public var isSession: Bool
    /// False for tasks and appointments that say nothing about health.
    public var isHealthData: Bool

    public init(id: String, title: String, time: ClockTime? = nil, minutes: Double? = nil, isDone: Bool = false,
                isSession: Bool = false, isHealthData: Bool = true) {
        self.id = id
        self.title = title
        self.time = time
        self.minutes = minutes
        self.isDone = isDone
        self.isSession = isSession
        self.isHealthData = isHealthData
    }
}

/// The facts Hera's texts look for. A fact about a metric has the metric's code as its id, scores included.
public enum HeraFactID {
    public static func score(_ kind: ScoreKind) -> String { kind.metric.rawValue }
    public static func driver(_ kind: ScoreKind, _ driver: String) -> String { "\(kind.rawValue).driver.\(driver)" }
    /// What the number is worth: still running, still learning, or without some of its inputs.
    public static func state(_ kind: ScoreKind) -> String { "\(kind.rawValue).state" }
    public static func metric(_ metric: MetricID) -> String { metric.rawValue }
    public static func week(_ metric: MetricID) -> String { "\(metric.rawValue).week" }
    public static func goal(_ metric: MetricID) -> String { "\(metric.rawValue).goal" }
    public static func mode(_ mode: DayMode) -> String { "dayMode.\(mode.rawValue)" }
    public static let alertPrefix = "alert."
    public static let planSession = "plan.session."
    public static let planItem = "plan.item."
    public static let planDone = "plan.done."
    public static let strainTarget = "strainTarget"
    public static let bedtime = "tonight.bedtime"
    public static let windDown = "tonight.windDown"
    public static let need = "tonight.need"
    /// Present when the bedtime can't cover the whole need.
    public static let isLimited = "tonight.isLimited"
    public static let caffeineCutoff = "caffeineCutoff"
    public static let noMoreCaffeine = "noMoreCaffeine"
    public static let journalOpen = "journal.open"
    public static let age = "age"
    public static let ageGap = "biologicalAge.gap"
    public static let labsOutside = "labs.outside"
    public static let labsTotal = "labs.total"
    public static let labsDay = "labs.day"

    // The Health Score. `HealthHistory.buddyFacts` writes them, answers and the tool `get_health_score` read them.
    public static let healthPrefix = "health."
    public static let healthTotal = "health.total"
    /// "stable", as on its page.
    public static let healthWord = "health.word"
    /// Points in the last 28 days, with a sign.
    public static let healthChange = "health.change"
    /// "health.pillar.body"
    public static let healthPillar = "health.pillar."
    /// "health.part.body.sleep", 0 to 100
    public static let healthPart = "health.part."
    public static let healthMissing = "health.missing"
    /// "health.step.1": a small step from the page.
    public static let healthStep = "health.step."
}

/// Turns what the engines know into facts. Only plain values and HeraBase types go in.
public enum HeraFacts {
    // MARK: Scores

    /// The score and its drivers. `driverLabel` gives an engine's code a name; the metric's title is used
    /// without it, and a driver with neither is left out. `typical`, `low` and `high` are the usual values of
    /// the score itself, when an engine knows them.
    public static func score(_ result: ScoreResult, day: DayKey, typical: Double? = nil, low: Double? = nil, high: Double? = nil,
                             driverLabel: (String) -> LocalText? = { _ in nil }) -> [BuddyFact] {
        let metric = result.kind.metric
        let format: FactFormat = switch result.state {
        case .noData(let reason): .missing(reason)
        case .tooEarly(let have, let need): .waiting(have: have, need: need)
        case .ready, .provisional, .calibrating, .partial: .metric(metric)
        }
        var facts = [BuddyFact(id: HeraFactID.score(result.kind), label: metric.info.title, number: result.state.hasNumber ? result.value : nil,
                               format: format, day: day, metric: metric, importance: .high, typical: typical, low: low, high: high)]
        if let note = stateNote(result.state, name: driverLabel) {
            facts.append(self.note(HeraFactID.state(result.kind), .both { tr("\(metric.title), state", "\(metric.title), Stand") }, note, day: day))
        }
        for driver in result.drivers where driver.isAvailable && result.state.hasNumber {
            guard let label = driverLabel(driver.id) ?? driver.metric?.info.title else { continue }
            // Recovery compares sleep with a good night. That isn't the usual one, and the sleep page shows the usual one.
            let isGoodNight = result.kind == .recovery && driver.metric == .sleepScore
            facts.append(BuddyFact(id: HeraFactID.driver(result.kind, driver.id), label: label, number: driver.value,
                                   format: driver.metric.map(FactFormat.metric) ?? .number(decimals: 0, unit: LocalText("", "")),
                                   day: day, metric: driver.metric, importance: .normal, typical: isGoodNight ? nil : driver.typical, effect: driver.effect))
        }
        return facts
    }

    private static func stateNote(_ state: ScoreState, name: (String) -> LocalText?) -> LocalText? {
        switch state {
        case .ready, .tooEarly, .noData: return nil
        case .provisional: return LocalText("the day is still running", "der Tag läuft noch")
        case .calibrating(let have, let need):
            return LocalText("still learning what is normal for you, day \(have) of \(need)", "lernt noch, was für dich normal ist, Tag \(have) von \(need)")
        case .partial(let missing):
            let names = missing.compactMap { name($0) ?? MetricID(rawValue: $0)?.info.title }
            guard !names.isEmpty else { return LocalText("some inputs are missing", "ein Teil der Daten fehlt") }
            return LocalText("without \(names.map(\.en).joined(separator: ", "))", "ohne \(names.map(\.de).joined(separator: ", "))")
        }
    }

    // MARK: Metrics

    /// One value with the person's usual range from the engine that owns it.
    public static func metric(_ id: MetricID, _ value: Double?, day: DayKey, typical: Double? = nil, low: Double? = nil, high: Double? = nil,
                              reason: NoDataReason = .nothingRecorded, importance: FactImportance = .normal) -> BuddyFact {
        let isThere = value?.isFinite ?? false
        return BuddyFact(id: HeraFactID.metric(id), label: id.info.title, number: value, format: isThere ? .metric(id) : .missing(reason),
                         day: day, metric: id, importance: importance, typical: isThere ? typical : nil,
                         low: isThere ? low : nil, high: isThere ? high : nil)
    }

    /// The last 7 days against the 7 before, as daily averages. nil with fewer than 4 days on either side,
    /// because one odd day would then decide (design choice).
    public static func week(_ id: MetricID, values: [DayKey: Double], until day: DayKey) -> BuddyFact? {
        func average(_ days: [DayKey]) -> Double? {
            let known = days.compactMap { values[$0] }.filter(\.isFinite)
            return known.count >= 4 ? Stats.mean(known) : nil
        }
        guard let now = average(day.lastDays(7)), let before = average((day - 7).lastDays(7)) else { return nil }
        let title = id.info.title
        return BuddyFact(id: HeraFactID.week(id), label: LocalText("\(title.en), average of 7 days", "\(title.de), Schnitt von 7 Tagen"),
                         number: now, format: .metric(id), day: day, metric: id, importance: .background, typical: before)
    }

    /// What the person aims for, for example 120 g of protein.
    public static func goal(_ id: MetricID, _ value: Double?, day: DayKey) -> BuddyFact? {
        guard let value, value.isFinite, value > 0 else { return nil }
        let title = id.info.title
        return BuddyFact(id: HeraFactID.goal(id), label: LocalText("\(title.en), goal", "\(title.de), Ziel"), number: value,
                         format: .metric(id), day: day, metric: id)
    }

    // MARK: Today

    /// Strain the day has room for, in percent.
    public static func strainTarget(low: Double, high: Double, day: DayKey) -> BuddyFact {
        BuddyFact(id: HeraFactID.strainTarget, label: LocalText("Strain target today", "Belastungsziel heute"), format: .metric(.strain),
                  day: day, metric: .strain, importance: .high, low: min(low, high), high: max(low, high))
    }

    /// `isLimited`: going to bed early enough for the whole need isn't realistic tonight.
    public static func tonight(bedtime: ClockTime?, windDown: ClockTime? = nil, needMinutes: Double? = nil, isLimited: Bool = false,
                               day: DayKey) -> [BuddyFact] {
        func clock(_ id: String, _ label: LocalText, _ time: ClockTime?) -> BuddyFact? {
            time.map { BuddyFact(id: id, label: label, number: Double($0.minutes), format: .clock, day: day, metric: .bedtime, importance: .high) }
        }
        var facts = [clock(HeraFactID.bedtime, LocalText("Bedtime tonight", "Schlafenszeit heute"), bedtime),
                     clock(HeraFactID.windDown, LocalText("Start winding down", "Runterkommen ab"), windDown)].compactMap { $0 }
        if let needMinutes {
            facts.append(BuddyFact(id: HeraFactID.need, label: LocalText("Sleep you need tonight", "Schlafbedarf heute Nacht"),
                                   number: needMinutes, format: .duration, day: day, metric: .sleepNeed))
        }
        if isLimited, bedtime != nil {
            facts.append(note(HeraFactID.isLimited, LocalText("Bedtime", "Schlafenszeit"),
                              LocalText("doesn't cover the full need tonight", "deckt heute nicht den ganzen Bedarf"), day: day))
        }
        return facts
    }

    /// The latest time for coffee. nil: any more today would still be there at bedtime.
    public static func caffeineCutoff(_ time: ClockTime?, day: DayKey) -> BuddyFact {
        let label = LocalText("Last coffee", "Letzter Kaffee")
        guard let time else {
            return note(HeraFactID.noMoreCaffeine, label, .noMoreToday, day: day)
        }
        return BuddyFact(id: HeraFactID.caffeineCutoff, label: label, number: Double(time.minutes), format: .clock, day: day, metric: .caffeine)
    }

    /// nil on a normal day: there is nothing to say about it.
    public static func mode(_ mode: DayMode, day: DayKey) -> BuddyFact? {
        guard mode != .normal else { return nil }
        return note(HeraFactID.mode(mode), LocalText("Day mode", "Tagesmodus"), .both { mode.title }, day: day, importance: .high)
    }

    /// Journal questions of a day that have no answer yet.
    public static func journalOpen(_ count: Int, day: DayKey) -> BuddyFact {
        BuddyFact(id: HeraFactID.journalOpen, label: LocalText("Open journal questions", "Offene Fragen im Journal"), number: Double(max(0, count)),
                  format: .number(decimals: 0, unit: LocalText("", "")), day: day, importance: .background)
    }

    public static func alert(_ alert: HeraAlert) -> BuddyFact {
        note(HeraFactID.alertPrefix + alert.id, alert.title, alert.text, day: alert.day, importance: alert.isImportant ? .critical : .high)
    }

    /// In the order of the day: open items with a time first, then those without, then what is done.
    public static func plan(_ items: [HeraPlanItem], day: DayKey) -> [BuddyFact] {
        let sorted = items.enumerated().sorted { a, b in
            let left = (a.element.isDone ? 1 : 0, a.element.time?.minutes ?? 1_440, a.offset)
            return left < (b.element.isDone ? 1 : 0, b.element.time?.minutes ?? 1_440, b.offset)
        }.map(\.element)
        return sorted.map { item in
            let kind = item.isDone ? HeraFactID.planDone : item.isSession ? HeraFactID.planSession : HeraFactID.planItem
            let details = LocalText.both {
                var parts = [item.time?.text].compactMap { $0 }
                if let minutes = item.minutes, minutes >= 1, minutes < 1_440 { parts.append(HeraFormat.duration(minutes: minutes)) }
                if item.isDone { parts.append(tr("done", "erledigt")) } else if parts.isEmpty { parts.append(tr("planned", "geplant")) }
                return parts.joined(separator: ", ")
            }
            return BuddyFact(id: kind + item.id, label: LocalText(item.title, item.title), number: item.time.map { Double($0.minutes) },
                             format: .words(details), day: day, importance: item.isDone ? .background : .normal, isHealthData: item.isHealthData)
        }
    }

    // MARK: Biology

    /// Whole years with a range, as the number isn't more exact than that (Biological Age spec 06).
    /// `exactAge` comes with decimals; the birth date itself never becomes a fact. `gap`: the years between the two ages as Biology
    /// says them, from the Monday of the result.
    public static func biologicalAge(_ value: Double?, exactAge: Double?, gap: Double? = nil, low: Double? = nil, high: Double? = nil, day: DayKey) -> [BuddyFact] {
        let years = LocalText("years", "Jahre")
        var estimate = metric(.biologicalAge, value, day: day, low: low, high: high, reason: .notEnoughHistory, importance: .high)
        if estimate.number != nil { estimate.format = .number(decimals: 0, unit: years) }
        var facts = [estimate]
        guard let exactAge, exactAge.isFinite, exactAge > 0 else { return facts }
        facts.append(BuddyFact(id: HeraFactID.age, label: LocalText("Age", "Alter"), number: exactAge.rounded(.down),
                               format: .number(decimals: 0, unit: years), day: day, importance: .background))
        if let value, value.isFinite {
            facts.append(BuddyFact(id: HeraFactID.ageGap, label: LocalText("Biological Age compared with your age", "Biologisches Alter im Vergleich zu deinem Alter"),
                                   number: gap ?? value - exactAge, format: .signed(decimals: 0, unit: years), day: day,
                                   metric: .biologicalAge))
        }
        return facts
    }

    /// The latest lab report. `outside`: values outside the range printed on it.
    public static func labs(total: Int, outside: Int, reportDay: DayKey) -> [BuddyFact] {
        guard total > 0 else { return [] }
        let plain = FactFormat.number(decimals: 0, unit: LocalText("", ""))
        return [BuddyFact(id: HeraFactID.labsTotal, label: LocalText("Values on your last lab report", "Werte in deinem letzten Befund"),
                          number: Double(total), format: plain, day: reportDay),
                BuddyFact(id: HeraFactID.labsOutside, label: LocalText("Lab values outside the report's range", "Laborwerte außerhalb des Bereichs im Befund"),
                          number: Double(min(max(0, outside), total)), format: plain, day: reportDay, importance: .high)]
    }

    /// A fact in words only.
    public static func note(_ id: String, _ label: LocalText, _ text: LocalText, day: DayKey, importance: FactImportance = .normal,
                            isHealthData: Bool = true) -> BuddyFact {
        BuddyFact(id: id, label: label, format: .words(text), day: day, importance: importance, isHealthData: isHealthData)
    }
}
