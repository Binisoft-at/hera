import Foundation
import HeraBase

/// The info sheet "How Hera finds patterns". Its rates were simulated with this engine (`theNumbersInTheText` in the tests): made-up
/// journals of 90 days with 180 days of numbers, 20 habits and 4 numbers, weekend and strain effects, and numbers that are new every
/// day, carry over (0.3) or drift for weeks. Without a real link 8 to 12 of 100 journals showed something, whether the habits changed
/// every day or came in streaks of 5 to 10 days (1,000 journals each; 4 to 10 of 100 with 60 days). With three real links of 0.8
/// standard deviations, 66 to 94 % of them were found with daily habits and 38 to 62 % with streaks of 6 days, and 11 to 18 % of the
/// shown links were not real. With 0.5 it was 16 to 42 %, 7 to 16 % and 18 to 37 % (500 journals each).
/// With a new run on each of 90 mornings, 65 to 78 of 100 journals without a link showed one at some time (200 journals each). Half of
/// these were gone after two mornings and about 5 % stayed for two weeks; of real links with 0.8, 44 to 78 % did.
public enum InsightMethod {
    public struct Section: Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var text: String
    }

    /// The line above today's questions.
    public static func windowNote(windowDays: Int = InsightSettings().windowDays) -> String {
        tr("Today's answers count for your patterns from tomorrow. Hera compares the last \(windowDays) days.",
           "Deine Antworten von heute zählen ab morgen für deine Muster. Hera vergleicht die letzten \(windowDays) Tage.")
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
                "Weekends, hard training, a slow trend and the day before change your numbers too. Hera takes these out first and compares what is left. If a habit almost always comes with one of them, Hera says that it can't tell them apart. Many numbers also go up and down for weeks by themselves. Hera measures how strongly each one does that and mostly compares days that are close to each other.",
                "Auch Wochenenden, hartes Training, ein langsamer Trend und der Vortag verändern deine Werte. Hera rechnet das zuerst heraus und vergleicht den Rest. Kommt eine Gewohnheit fast immer mit einem davon vor, sagt Hera, dass sie sich nicht trennen lassen. Viele Werte schwanken außerdem wochenlang von selbst. Hera misst, wie stark jeder das tut, und vergleicht vor allem Tage, die nah beieinander liegen.")),
            Section(id: "chance", title: tr("Could it be chance?", "Könnte es Zufall sein?"), text: tr(
                "Hera shuffles your days thousands of times and looks how often a difference this large appears by itself. Because many habits are tested at once, the limit is stricter than for a single one. Some chance findings still get through: in simulations about 10 of 100 journals without any real link showed something on a given day, also when habits came in streaks and the numbers drifted for weeks. Next to real links, about one in seven shown links was not real, and up to one in three when the real effects were small. Whoever looks every day sees more of them: within three months most of the journals without a link showed something at some time, half of it for no more than two days. That is why every card says since when Hera has seen the pattern. One that stays for weeks counts more.",
                "Hera mischt deine Tage tausende Male und schaut, wie oft ein so großer Unterschied von selbst entsteht. Weil viele Gewohnheiten gleichzeitig geprüft werden, ist die Grenze strenger als bei einer einzelnen. Ein paar Zufallstreffer rutschen trotzdem durch: In Simulationen zeigten etwa 10 von 100 Tagebüchern ganz ohne echten Zusammenhang an einem bestimmten Tag doch etwas an, auch wenn die Gewohnheiten viele Tage am Stück liefen und die Werte wochenlang schwankten. Neben echten Zusammenhängen war etwa jeder siebte gezeigte nicht echt, und bis zu jeder dritte, wenn die echten Effekte klein waren. Wer jeden Tag nachsieht, sieht mehr davon: Innerhalb von drei Monaten zeigten die meisten Tagebücher ohne Zusammenhang irgendwann etwas an, die Hälfte davon höchstens zwei Tage lang. Darum steht auf jeder Karte, seit wann Hera das Muster sieht. Eines, das über Wochen bleibt, zählt mehr.")),
            Section(id: "missed", title: tr("What Hera misses", "Was Hera übersieht"), text: tr(
                "A clear link with a habit that changes from day to day was found in 7 to 9 of 10 simulations with 90 days. When the habit came in streaks of about six days, it was only 4 to 6 of 10, because there are fewer changes to compare. Small effects are mostly missed. More days help, and so does an experiment in which a coin chooses the days.",
                "Ein deutlicher Zusammenhang mit einer Gewohnheit, die von Tag zu Tag wechselt, wurde mit 90 Tagen in 7 bis 9 von 10 Simulationen gefunden. Lief die Gewohnheit etwa sechs Tage am Stück, waren es nur 4 bis 6 von 10, weil es weniger Wechsel zum Vergleichen gibt. Kleine Effekte werden meistens übersehen. Mehr Tage helfen, und auch ein Experiment, bei dem eine Münze die Tage wählt.")),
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
