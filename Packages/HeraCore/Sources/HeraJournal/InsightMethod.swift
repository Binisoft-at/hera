import Foundation
import HeraBase

/// The info sheet "How Hera finds patterns". Its error rates were simulated with this engine: 1,200 made-up journals of 90 days,
/// 20 factors and 4 numbers, with weekend and strain effects, half of them with days that carry over (0.3). Without a real link
/// 14 to 15 of 100 runs showed something. With three real links of 0.8 standard deviations, 62 to 68 % of them were found and
/// about 18 % of all shown links were not real. All of this holds for habits that change from day to day. With habits in streaks
/// of 5 to 10 days and numbers that drift for weeks, 32 to 57 of 100 runs without a real link showed something (60 runs each).
public enum InsightMethod {
    public struct Section: Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var text: String
    }

    /// The line above today's questions.
    public static func windowNote(windowDays: Int = InsightSettings().windowDays) -> String {
        tr("Today's answers feed the \(windowDays)-day window behind tomorrow's insights.",
           "Deine Antworten von heute fließen in das \(windowDays)-Tage-Fenster hinter den Mustern von morgen ein.")
    }

    public static var sections: [Section] {
        let few = InsightSettings.daysForAverages, enough = InsightSettings.daysForClaim, amounts = InsightSettings.daysForAmounts
        return [
            Section(id: "question", title: tr("The question", "Die Frage"), text: tr(
                "For every habit Hera compares the days with it and the days without it. What counts is the number right after: the night, the next morning, or the next day. Only one distance is tested, because trying many would create chance findings.",
                "Für jede Gewohnheit vergleicht Hera die Tage damit und die Tage ohne sie. Es zählt der Wert gleich danach: die Nacht, der nächste Morgen oder der nächste Tag. Geprüft wird nur ein Abstand, weil viele Versuche Zufallstreffer erzeugen würden.")),
            Section(id: "answers", title: tr("No answer is not a no", "Keine Antwort ist kein Nein"), text: tr(
                "Days without an answer are left out. Answers copied from yesterday count half until you have looked at them. Sick days are left out, because being ill moves everything more than any habit.",
                "Tage ohne Antwort zählen nicht mit. Von gestern kopierte Antworten zählen halb, bis du sie angesehen hast. Kranke Tage bleiben draußen, weil Kranksein alles stärker bewegt als jede Gewohnheit.")),
            Section(id: "fair", title: tr("A fair comparison", "Ein fairer Vergleich"), text: tr(
                "Weekends, hard training, a slow trend and the day before change your numbers too. Hera takes these out first and compares what is left. If a habit almost always comes with one of them, Hera says that it can't tell them apart.",
                "Auch Wochenenden, hartes Training, ein langsamer Trend und der Vortag verändern deine Werte. Hera rechnet das zuerst heraus und vergleicht den Rest. Kommt eine Gewohnheit fast immer mit einem davon vor, sagt Hera, dass sie sich nicht trennen lassen.")),
            Section(id: "chance", title: tr("Could it be chance?", "Könnte es Zufall sein?"), text: tr(
                "Hera shuffles your days thousands of times and looks how often a difference this large appears by itself. Because many habits are tested at once, the limit is stricter than for a single one. Some chance findings still get through: in simulations almost one in five shown links was not real, and in about 15 of 100 runs without any real link something was shown anyway. That holds for habits that change from day to day. When habits come in streaks and the numbers drift for weeks by themselves, it was 30 to 60 of 100. Then only an experiment helps in which a coin chooses the days.",
                "Hera mischt deine Tage tausende Male und schaut, wie oft ein so großer Unterschied von selbst entsteht. Weil viele Gewohnheiten gleichzeitig geprüft werden, ist die Grenze strenger als bei einer einzelnen. Ein paar Zufallstreffer rutschen trotzdem durch: In Simulationen war fast jeder fünfte gezeigte Zusammenhang nicht echt, und in rund 15 von 100 Durchläufen ganz ohne echten Zusammenhang wurde doch etwas angezeigt. Das gilt für Gewohnheiten, die von Tag zu Tag wechseln. Laufen sie viele Tage am Stück und schwanken die Werte wochenlang von selbst, waren es 30 bis 60 von 100. Dann hilft nur ein Experiment, bei dem eine Münze die Tage wählt.")),
            Section(id: "words", title: tr("What the words mean", "Was die Worte bedeuten"), text: tr(
                "“\(InsightTier.early.title)”: \(few) to \(enough - 1) days on the smaller side, averages only. “\(InsightTier.likely.title)”: at least \(enough) days on both sides, large enough to matter and unlikely to be chance. “\(InsightTier.strong.title)”: clearer still, and the same in both halves of the time. “\(InsightTier.noClearLink.title)”: nothing found yet, which doesn't mean that there is nothing.",
                "„\(InsightTier.early.title)“: \(few) bis \(enough - 1) Tage auf der kleineren Seite, nur Durchschnitte. „\(InsightTier.likely.title)“: mindestens \(enough) Tage auf beiden Seiten, groß genug, um eine Rolle zu spielen, und wahrscheinlich kein Zufall. „\(InsightTier.strong.title)“: noch deutlicher und in beiden Hälften der Zeit gleich. „\(InsightTier.noClearLink.title)“: bisher nichts gefunden. Das heißt nicht, dass da nichts ist.")),
            Section(id: "amounts", title: tr("Amounts", "Mengen"), text: tr(
                "For amounts Hera looks at more and less, for example per drink or per 100 mg. That takes at least \(amounts) days. Single extreme days are pulled in, so one evening doesn't decide the result.",
                "Bei Mengen schaut Hera auf mehr und weniger, zum Beispiel pro Getränk oder pro 100 mg. Dafür braucht es mindestens \(amounts) Tage. Einzelne extreme Tage werden abgeschwächt, damit nicht ein Abend das Ergebnis bestimmt.")),
            Section(id: "limits", title: tr("A pattern, not a cause", "Ein Muster, keine Ursache"), text: tr(
                "Two things can go together without one making the other. If a pattern interests you, try an experiment: change one thing for two weeks and compare. Ask few questions and answer them every day; that helps more than a long list. Never change medication based on this.",
                "Zwei Dinge können gemeinsam auftreten, ohne dass eines das andere auslöst. Wenn dich ein Muster interessiert, mach ein Experiment: Ändere zwei Wochen lang eine Sache und vergleiche. Wenige Fragen, jeden Tag beantwortet, bringen mehr als eine lange Liste. Ändere nie Medikamente aufgrund dieser Auswertung.")),
        ]
    }
}
