import Foundation
import HeraBase

/// Writes the sentences about insights. Only this file turns codes into words, so the wording rules hold everywhere: links and
/// patterns, never causes; always the number of days and the range; no advice.
public enum InsightText {
    /// "Alcohol: Recovery 7 points lower". For amounts: "Caffeine, per 100 mg: Time asleep 12 min shorter".
    public static func headline(_ result: InsightResult, _ factor: JournalFactor) -> String {
        guard let estimate = result.estimate, result.tier.isFinding else { return "\(factor.title.text) · \(result.metric.title)" }
        return "\(subject(factor)): \(result.metric.title) \(difference(estimate.difference, result.metric))"
    }

    /// The complete text of a comparison, for the card, the detail page and the buddy, who must not change it.
    public static func sentence(_ result: InsightResult, _ factor: JournalFactor) -> String {
        switch result.tier {
        case .collecting: collecting(result, factor)
        case .early: early(result, factor)
        case .notSeparable: notSeparable(result)
        case .noClearLink: noClearLink(result, factor)
        case .likely, .strong: finding(result, factor)
        }
    }

    /// What the headline doesn't say yet, for rows below each other: "Likely 3 to 11 points, the next morning. 20 days with, 40 without."
    /// That a pattern is no proof stands once below the rows. nil without a finding.
    public static func brief(_ result: InsightResult, _ factor: JournalFactor) -> String? {
        guard result.tier.isFinding, let estimate = result.estimate, let outcome = JournalOutcome.of(result.metric) else { return nil }
        let unit = unit(result.metric).plural.text, space = unit == "%" && !HeraLanguage.isGerman || unit.isEmpty ? "" : "\u{00A0}"
        let range = range(estimate, result.metric) + space + unit
        let text = tr("Likely \(range), \(outcome.momentText). ", "Wahrscheinlich \(range), \(outcome.momentText). ") + days(result, factor) + "."
        return factor.isMedicine ? text + " " + medicineNote : text
    }

    /// The text of a card. Factors that can't be told apart get one sentence together. `factors` = catalogue and own factors.
    public static func sentence(_ card: InsightCard, factors: [JournalFactor]) -> String {
        guard let first = card.results.first else { return "" }
        let named = card.factorIDs.compactMap { id in factors.first { $0.id == id } }
        guard let factor = factors.first(where: { $0.id == first.factorID }) else { return "" }
        guard named.count > 1 else { return sentence(first, factor) }
        return together(named) + " " + sentence(first, factor)
    }

    /// "“Alcohol” and “Late meal” usually happen together, so their effects can't be told apart."
    static func together(_ factors: [JournalFactor]) -> String {
        let quoted = factors.map { tr("“\($0.title.text)”", "„\($0.title.text)“") }
        let list = quoted.dropLast().joined(separator: ", ") + tr(" and ", " und ") + (quoted.last ?? "")
        return tr("\(list) usually happen together, so their effects can't be told apart.",
                  "\(list) kommen meist gemeinsam vor, darum lassen sich die Effekte nicht trennen.")
    }

    // MARK: One sentence per tier

    private static func finding(_ result: InsightResult, _ factor: JournalFactor) -> String {
        guard let estimate = result.estimate, let outcome = JournalOutcome.of(result.metric) else { return "" }
        let name = subject(factor), metric = result.metric.title
        let change = difference(estimate.difference, result.metric)
        let range = range(estimate, result.metric)
        var text = tr("\(name): \(metric) \(change) \(outcome.momentText), on average (likely range \(range)). ",
                      "\(name): \(metric) im Schnitt \(change) \(outcome.momentText) (wahrscheinlicher Bereich \(range)). ")
        text += days(result, factor) + adjusted(result.adjustedFor) + ". "
        text += tr("A pattern in your data, not proof of cause.", "Ein Muster in deinen Daten, kein Beweis für eine Ursache.")
        if factor.isMedicine {
            text += " " + medicineNote
        }
        return text
    }

    private static func noClearLink(_ result: InsightResult, _ factor: JournalFactor) -> String {
        guard let estimate = result.estimate else { return result.tier.title }
        // Rounded up: promising to notice less than the data can show would be wrong.
        let size = amount(estimate.smallestDetectable, result.metric, rounding: .up)
        return tr("No clear link so far. With your data we would notice a difference of about \(size) or more; smaller effects could still exist.",
                  "Bisher kein klarer Zusammenhang. Mit deinen Daten würden wir einen Unterschied ab etwa \(size) bemerken; kleinere Effekte sind trotzdem möglich.")
            + " " + days(result, factor) + "."
    }

    private static func early(_ result: InsightResult, _ factor: JournalFactor) -> String {
        guard let with = result.averageWith, let without = result.averageWithout else { return result.tier.title }
        let a = average(with, result.metric), b = average(without, result.metric)
        let averages: String
        switch result.split {
        case .yesNo, .anyAgainstNone: averages = tr("\(a) with, \(b) without", "\(a) mit, \(b) ohne")
        case .aboveMedian:
            let words = moreAndLess(factor)
            averages = tr("\(a) on days \(words.more), \(b) on days \(words.less)", "\(a) an Tagen \(words.more), \(b) an Tagen \(words.less)")
        }
        return tr("Averages so far: \(averages). Too few days to tell.", "Durchschnitt bisher: \(averages). Noch zu wenige Tage für eine Aussage.")
            + (copiedNote(result).map { " " + $0 } ?? "")
    }

    /// Why more days are missing than one would count: only while something is missing and answers were copied.
    public static func copiedNote(_ result: InsightResult) -> String? {
        guard result.copiedDays > 0, result.daysMissing > 0 else { return nil }
        return tr("Copied answers count half until you confirm them.", "Übernommene Antworten zählen halb, bis du sie bestätigst.")
    }

    private static func collecting(_ result: InsightResult, _ factor: JournalFactor) -> String {
        let need = InsightSettings.daysForAverages, group = result.smallerGroup
        let have = min(need, Int(group.days.rounded(.down)))
        let text: String
        switch result.split {
        case .yesNo, .anyAgainstNone:
            text = group.isWith ? tr("\(have) of \(need) days with it so far.", "Bisher \(have) von \(need) Tagen damit.")
                : tr("\(have) of \(need) days without it so far.", "Bisher \(have) von \(need) Tagen ohne.")
        case .aboveMedian:
            let words = moreAndLess(factor), side = group.isWith ? words.more : words.less
            text = tr("\(have) of \(need) days \(side) so far.", "Bisher \(have) von \(need) Tagen \(side).")
        }
        return text + (copiedNote(result).map { " " + $0 } ?? "")
    }

    private static func notSeparable(_ result: InsightResult) -> String {
        switch result.sameDaysAs {
        case .weekend: tr("Almost always happens on the same evenings of the week, so it can't be told apart from the weekend.",
                          "Kommt fast immer an denselben Abenden der Woche vor und lässt sich darum nicht vom Wochenende trennen.")
        case .strain: tr("Almost always happens on days with the same strain, so it can't be told apart from it.",
                         "Kommt fast immer an Tagen mit gleicher Belastung vor und lässt sich darum nicht davon trennen.")
        case .trend: tr("Started or stopped at one point, so it can't be told apart from other changes since then.",
                        "Hat an einem Punkt begonnen oder aufgehört und lässt sich darum nicht von anderen Änderungen seither trennen.")
        case .dayBefore, nil: tr("Hardly varies on its own, so its effect can't be told apart from other things.",
                                 "Ändert sich kaum für sich allein, darum lässt sich der Effekt nicht von anderem trennen.")
        }
    }

    // MARK: Pieces

    static var medicineNote: String {
        tr("Don't change medication based on this.", "Ändere deine Medikamente nicht aufgrund dieser Auswertung.")
    }

    /// "Alcohol", "Caffeine, per 100 mg"
    static func subject(_ factor: JournalFactor) -> String {
        factor.title.text + (factor.answer.effectStepText.map { ", " + $0 } ?? "")
    }

    /// Since when a pattern is there. Chance findings are mostly gone after a few days. nil without a finding.
    public static func since(_ result: InsightResult, today: DayKey) -> String? {
        guard result.tier.isFinding, let first = result.foundSince, first <= today else { return nil }
        let days = today - first
        if result.isNew(on: today) {
            return switch days {
            case 0: tr("New today. If it stays for more than a week, it counts more.", "Heute neu. Bleibt es länger als eine Woche, zählt es mehr.")
            case 1: tr("New since yesterday. If it stays for more than a week, it counts more.", "Seit gestern neu. Bleibt es länger als eine Woche, zählt es mehr.")
            default: tr("New for \(days) days. If it stays for more than a week, it counts more.", "Seit \(days) Tagen neu. Bleibt es länger als eine Woche, zählt es mehr.")
            }
        }
        return days < 21 ? tr("There for \(days) days", "Seit \(days) Tagen da") : tr("There for \(days / 7) weeks", "Seit \(days / 7) Wochen da")
    }

    /// "20 days with, 40 without"
    public static func days(_ result: InsightResult, _ factor: JournalFactor) -> String {
        let with = result.daysWith, without = result.daysWithout
        switch result.split {
        case .yesNo, .anyAgainstNone:
            return tr("\(with) \(with == 1 ? "day" : "days") with, \(without) without", "\(with) \(with == 1 ? "Tag" : "Tage") mit, \(without) ohne")
        case .aboveMedian:
            let words = moreAndLess(factor)
            return tr("\(with) \(with == 1 ? "day" : "days") \(words.more), \(without) \(words.less)",
                      "\(with) \(with == 1 ? "Tag" : "Tage") \(words.more), \(without) \(words.less)")
        }
    }

    private static func moreAndLess(_ factor: JournalFactor) -> (more: String, less: String) {
        switch factor.answer {
        case .yesNo, .amount: (tr("with more", "mit mehr"), tr("with less", "mit weniger"))
        case .scale: (tr("with a higher rating", "mit höherer Bewertung"), tr("with a lower rating", "mit niedrigerer Bewertung"))
        case .time: (tr("with a later time", "mit späterer Uhrzeit"), tr("with an earlier time", "mit früherer Uhrzeit"))
        }
    }

    /// ", adjusted for weekend, strain and trend". The day before is part of the method and explained there.
    static func adjusted(_ confounders: [InsightConfounder]) -> String {
        let names = confounders.filter { $0 != .dayBefore }.map(\.title)
        guard let last = names.last else { return "" }
        let list = names.count > 1 ? names.dropLast().joined(separator: ", ") + tr(" and ", " und ") + last : last
        return tr(", adjusted for \(list)", ", bereinigt um \(list)")
    }

    /// "7 points lower", "12 min shorter", "4% higher"
    public static func difference(_ value: Double, _ metric: MetricID) -> String {
        let word: String
        if case .duration = metric.info.format {
            word = value < 0 ? tr("shorter", "kürzer") : tr("longer", "länger")
        } else {
            word = value < 0 ? tr("lower", "niedriger") : tr("higher", "höher")
        }
        return amount(abs(value), metric) + " " + word
    }

    /// "3 to 11" when both ends point the same way, "−2 to +9" otherwise.
    public static func range(_ estimate: InsightEstimate, _ metric: MetricID) -> String {
        let decimals = decimals(estimate.difference, metric)
        guard estimate.low * estimate.high > 0 else {
            return HeraFormat.signed(estimate.low, decimals: decimals) + tr(" to ", " bis ") + HeraFormat.signed(estimate.high, decimals: decimals)
        }
        let ends = [abs(estimate.low), abs(estimate.high)].sorted().map { HeraFormat.number($0, decimals: decimals) }
        return ends[0] + tr(" to ", " bis ") + ends[1]
    }

    /// "7 points", "1.4 bpm", "12 min", "4%"
    public static func amount(_ value: Double, _ metric: MetricID, rounding: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> String {
        let decimals = decimals(value, metric)
        let factor = decimals == 0 ? 1.0 : 10.0
        let rounded = (value * factor).rounded(rounding) / factor
        return unit(metric).text(rounded)
    }

    /// Small differences need a decimal, large ones would only pretend to be exact.
    private static func decimals(_ value: Double, _ metric: MetricID) -> Int { abs(value) < 1.95 ? 1 : 0 }

    private static func unit(_ metric: MetricID) -> JournalUnit {
        if JournalOutcome.of(metric)?.isRelative == true { return JournalCatalog.percent }
        if case .duration = metric.info.format { return JournalUnit(JournalCatalog.minutes.plural) }
        // Scores are written with "%", but a difference of 7 on that scale is 7 points, not 7 percent.
        if metric.info.group == .scores || metric == .mood { return JournalCatalog.points }
        return JournalUnit(metric.info.unit)
    }

    /// An average as people know it from the app; scores without their percent sign, because the difference is in points.
    private static func average(_ value: Double, _ metric: MetricID) -> String {
        metric.text(value, withUnit: metric.info.group != .scores)
    }
}
