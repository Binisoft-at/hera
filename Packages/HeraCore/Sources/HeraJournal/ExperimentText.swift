import Foundation
import HeraBase

/// Titles, status and result sentences of experiments.
public enum ExperimentText {
    /// "14 days without caffeine after 12:00", "Water: at least 2,500 ml, for 14 days".
    public static func title(_ experiment: JournalExperiment, _ factor: JournalFactor) -> String {
        let days = changedDays(experiment)
        if let condition = condition(experiment.goal, factor) {
            return tr("\(days) \(days == 1 ? "day" : "days") \(condition)", "\(days) \(days == 1 ? "Tag" : "Tage") \(condition)")
        }
        return tr("\(goal(experiment.goal, factor)), for \(days) \(days == 1 ? "day" : "days")",
                  "\(goal(experiment.goal, factor)), \(days) \(days == 1 ? "Tag" : "Tage") lang")
    }

    /// What to do on a day with the change: "Without caffeine after 12:00", "Water: at least 2,500 ml".
    public static func goal(_ goal: ExperimentGoal, _ factor: JournalFactor) -> String {
        if let condition = condition(goal, factor) { return condition.prefix(1).uppercased() + condition.dropFirst() }
        let limit = switch goal {
        case .atLeast(let value): tr("at least ", "mindestens ") + number(value, factor)
        case .atMost(let value): tr("at most ", "höchstens ") + number(value, factor)
        case .notAfter(let time): tr("not after ", "nicht nach ") + time.text
        case .avoid, .include: ""
        }
        return "\(factor.title.text): \(limit)"
    }

    /// "Day 5 of 14, as usual", "Day 3 of 14, with the change".
    public static func status(_ experiment: JournalExperiment, today: DayKey) -> String {
        switch experiment.phase(on: today) {
        case .notStarted(1): tr("Starts tomorrow", "Beginnt morgen")
        case .notStarted(let days): tr("Starts in \(days) days", "Beginnt in \(days) Tagen")
        case .asUsual(let day, let count): tr("Day \(day) of \(count), as usual", "Tag \(day) von \(count), wie gewohnt")
        case .changed(let day, let count): tr("Day \(day) of \(count), with the change", "Tag \(day) von \(count), mit der Änderung")
        case .finished: tr("Finished", "Abgeschlossen")
        }
    }

    /// The complete result of one number.
    public static func sentence(_ outcome: ExperimentOutcome, of result: ExperimentResult, _ experiment: JournalExperiment,
                                _ factor: JournalFactor) -> String {
        guard let estimate = outcome.estimate, result.problem == nil else {
            return problem(result, experiment) ?? tooFewDays(outcome)
        }
        let compared = tr("Compared: \(outcome.daysChanged) and \(outcome.daysUsual) days", "Verglichen: \(outcome.daysChanged) und \(outcome.daysUsual) Tage")
            + InsightText.adjusted(outcome.adjustedFor) + "."
        guard outcome.tier.isFinding else {
            let size = InsightText.amount(estimate.smallestDetectable, outcome.metric, rounding: .up)
            return tr("\(outcome.metric.title): no clear difference. With these days we would notice about \(size) or more; smaller effects could still exist. ",
                      "\(outcome.metric.title): kein klarer Unterschied. Mit diesen Tagen würden wir etwa \(size) oder mehr bemerken; kleinere Effekte sind trotzdem möglich. ")
                + compared + " " + adherence(result.adherence) + (unknownUsual(result.adherence).map { " " + $0 } ?? "")
        }
        let change = InsightText.difference(estimate.difference, outcome.metric), range = InsightText.range(estimate, outcome.metric)
        let metric = outcome.metric.title
        let main: String, limits: String
        switch experiment.design {
        case .beforeAfter(let usual, _):
            main = tr("\(title(experiment, factor)): \(metric) \(change) than in the \(usual) days before, on average (likely range \(range)).",
                      "\(title(experiment, factor)): \(metric) im Schnitt \(change) als in den \(usual) Tagen davor (wahrscheinlicher Bereich \(range)).")
            limits = tr("When a number drifts for weeks by itself, about one in ten of these comparisons shows a difference that isn't real, and more when Hera has known the number for less than a month. Other things may have changed at the same time, so this is a hint, not proof.",
                        "Wenn ein Wert wochenlang von selbst schwankt, zeigt etwa jeder zehnte dieser Vergleiche einen Unterschied, der nicht echt ist, und mehr davon, wenn Hera den Wert vorher keinen Monat lang kannte. Auch anderes kann sich gleichzeitig geändert haben, also ist das ein Hinweis, kein Beweis.")
        case .coinFlip:
            let days = condition(experiment.goal, factor) ?? tr("with the change", "mit der Änderung")
            main = tr("In your \(experiment.totalDays)-day experiment, \(metric) was \(change) on days \(days), on average (likely range \(range)).",
                      "In deinem \(experiment.totalDays)-Tage-Experiment: \(metric) im Schnitt \(change) an Tagen \(days) (wahrscheinlicher Bereich \(range)).")
            limits = tr("A coin chose the days, so weekends and other habits are spread over both sides.",
                        "Eine Münze hat die Tage gewählt, darum verteilen sich Wochenenden und andere Gewohnheiten auf beide Seiten.")
        }
        let medicine = factor.isMedicine ? " " + InsightText.medicineNote : ""
        return [main, compared, adherence(result.adherence), unknownUsual(result.adherence), limits].compactMap(\.self).joined(separator: " ") + medicine
    }

    /// Why there is no comparison, or nil when there is one.
    public static func problem(_ result: ExperimentResult, _ experiment: JournalExperiment) -> String? {
        switch result.problem {
        case .notFinished:
            tr("The result comes on \(HeraFormat.day(experiment.resultDay)). Looking earlier would make chance findings more likely.",
               "Das Ergebnis kommt am \(HeraFormat.day(experiment.resultDay)). Früher hinzuschauen würde Zufallstreffer wahrscheinlicher machen.")
        case .notKept:
            adherence(result.adherence) + " " + tr("That is too little for a fair comparison.", "Das ist zu wenig für einen fairen Vergleich.")
        case .phasesAlike:
            tr("You already did this on \(result.adherence.usualKept) of \(result.adherence.usualAnswered) usual days with an answer, so there is hardly a difference to compare.",
               "Du hast das schon an \(result.adherence.usualKept) von \(result.adherence.usualAnswered) gewöhnlichen Tagen mit Antwort gemacht, darum gibt es kaum einen Unterschied zu vergleichen.")
        case nil: nil
        }
    }

    /// "You kept to it on 12 of 14 days (1 without an answer)."
    public static func adherence(_ adherence: ExperimentAdherence) -> String {
        let open = adherence.unanswered
        let note = open > 0 ? tr(" (\(open) without an answer)", " (\(open) ohne Antwort)") : ""
        return tr("You kept to it on \(adherence.kept) of \(adherence.days) days\(note).",
                  "Du hast es an \(adherence.kept) von \(adherence.days) Tagen geschafft\(note).")
    }

    /// "Only 3 of 14 usual days have an answer, …". nil when enough of them do.
    static func unknownUsual(_ adherence: ExperimentAdherence) -> String? {
        guard !adherence.isUsualKnown else { return nil }
        let have = adherence.usualAnswered, days = adherence.usualDays
        let first = switch have {
        case 0: tr("None of the \(days) usual days has an answer", "Keiner der \(days) gewöhnlichen Tage hat eine Antwort")
        case 1: tr("Only 1 of \(days) usual days has an answer", "Nur 1 von \(days) gewöhnlichen Tagen hat eine Antwort")
        default: tr("Only \(have) of \(days) usual days have an answer", "Nur \(have) von \(days) gewöhnlichen Tagen haben eine Antwort")
        }
        return first + tr(", so it isn't clear how much really changed.", ", darum ist unklar, wie viel sich wirklich geändert hat.")
    }

    private static func tooFewDays(_ outcome: ExperimentOutcome) -> String {
        let have = min(outcome.daysChanged, outcome.daysUsual), need = InsightSettings.daysForClaim
        guard have < need else { return outcome.metric.title + ": " + InsightTier.notSeparable.title }
        return tr("\(outcome.metric.title): only \(have) comparable days on one side. It takes at least \(need).",
                  "\(outcome.metric.title): nur \(have) vergleichbare Tage auf einer Seite. Es braucht mindestens \(need).")
    }

    private static func changedDays(_ experiment: JournalExperiment) -> Int {
        experiment.schedule.count { $0 }
    }

    /// "without alcohol", "with “Morning light”", "without caffeine after 12:00". nil when the goal reads better with a colon.
    private static func condition(_ goal: ExperimentGoal, _ factor: JournalFactor) -> String? {
        let title = factor.titleInSentence
        // Several words don't bend correctly after "ohne" and "mit", so they are quoted as the journal shows them.
        let name = title.contains(" ") ? tr("“\(factor.title.text)”", "„\(factor.title.text)“") : title
        switch (goal, factor.id) {
        // Habits people try out most, in words instead of quotes.
        case (.avoid, "deviceInBed"): return tr("without a device in bed", "ohne Handy im Bett")
        case (.avoid, "lateMeal"): return tr("without a late meal", "ohne spätes Essen")
        case (.avoid, _): return tr("without \(name)", "ohne \(name)")
        case (.include, _): return tr("with \(name)", "mit \(name)")
        case (.notAfter(let time), "lastCaffeine"): return tr("without caffeine after \(time.text)", "ohne Koffein nach \(time.text)")
        case (.notAfter(let time), "lastMeal"): return tr("without food after \(time.text)", "ohne Essen nach \(time.text)")
        default: return nil
        }
    }

    private static func number(_ value: Double, _ factor: JournalFactor) -> String {
        guard case .amount(let unit, _, _, _, _) = factor.answer else { return HeraFormat.number(value) }
        return unit.text(value)
    }
}

public extension JournalExperiment {
    /// Ready-made ideas: common questions with a goal that is easy to keep and to measure. The change starts on `day`.
    static func suggestions(startingOn day: DayKey) -> [JournalExperiment] {
        func idea(_ factor: String, _ goal: ExperimentGoal, _ outcomes: [MetricID]) -> JournalExperiment {
            startingChange(on: day, id: "idea.\(factor)", factorID: factor, goal: goal, outcomes: outcomes)
        }
        return [
            idea("lastCaffeine", .notAfter(ClockTime(minutes: 12 * 60)), [.timeAsleep, .sleepScore]),
            idea("alcohol", .avoid, [.recovery, .hrv]),
            // Nicotine speeds up the heart, so the pulse asleep is where a change shows first.
            idea("cigarettes", .avoid, [.sleepingHeartRate, .hrv]),
            idea("deviceInBed", .avoid, [.sleepScore, .timeAsleep]),
            idea("lateMeal", .avoid, [.sleepingHeartRate, .sleepScore]),
            idea("morningSun", .include, [.sleepScore, .timeAsleep]),
            idea("windDown", .include, [.sleepLatency, .sleepScore]),
        ]
    }
}
