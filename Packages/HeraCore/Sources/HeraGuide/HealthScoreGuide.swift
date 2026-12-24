import HeraBase

public extension MetricID {
    /// Nothing calculates the Health Score yet. Until its page is there, no list and no search offers these numbers.
    static let unfinished: Set<MetricID> = [.healthScore, .bodyScore, .mindScore, .soulScore]
}

extension ScoreGuide {
    static let healthScore = ScoreGuide(
        .healthScore,
        question: both("How are Body, Mind and Soul doing?", "Wie geht es Körper, Geist und Seele?"),
        steps: [
            tip("calendar", "Six weeks", "Sechs Wochen",
                "I look at the last six weeks. Newer days count more.",
                "Ich schaue auf die letzten sechs Wochen. Neuere Tage zählen mehr."),
            tip("chart.xyaxis.line", "0 to 100 for each part", "0 bis 100 für jeden Teil",
                "Each part gets 0 to 100 from curves with sources.",
                "Jeder Teil bekommt 0 bis 100 aus Kurven mit Quellen."),
            tip("questionmark.circle", "What is missing", "Was fehlt",
                "What I don't know has no weight. It isn't zero.",
                "Was ich nicht weiß, hat kein Gewicht. Es ist nicht null."),
            GuideTip("square.stack.3d.up", both("One owner for each part", "Ein Teil, eine Quelle"),
                     LocalText("If Maria, George, Nina or Serena has a score, theirs counts.",
                               "Hat Maria, George, Nina oder Serena einen Wert, zählt der.",
                               alone: .init(.maria, "Every part has one place where it counts, so nothing counts twice.",
                                            "Jeder Teil zählt an genau einer Stelle, damit nichts doppelt zählt."))),
            tip("scalemass", "The weights", "Die Gewichte",
                "The weights are my choice. There is no study that fixes them.",
                "Die Gewichte habe ich gewählt. Keine Studie legt sie fest."),
        ],
        parts: [
            ScorePart("body", both("Body", "Körper"), weight: 40,
                      both("Of this part sleep counts 25%, fitness 20%, movement and nutrition 15% each, Recovery 10%, body values 8%, alcohol and smoking 7%.",
                           "Davon zählen Schlaf 25 %, Fitness 20 %, Bewegung und Ernährung je 15 %, Erholung 10 %, Körperwerte 8 %, Alkohol und Rauchen 7 %.")),
            ScorePart("mind", both("Mind", "Geist"), weight: 30,
                      both("Of this part how you feel counts 55%, stress 30% and daylight 15%.",
                           "Davon zählen dein Befinden 55 %, Stress 30 % und Tageslicht 15 %.")),
            ScorePart("soul", both("Soul", "Seele"), weight: 30,
                      both("Of this part calm and meaning count 45%, people 40% and nature 15%.",
                           "Davon zählen Ruhe und Sinn 45 %, Menschen 40 % und Natur 15 %.")),
        ],
        notIncluded: [
            tip("square.on.square", "What is made of the same numbers", "Was aus denselben Zahlen besteht",
                "Strain, Energy, Biological Age, tasks and focus time: they are made of the same numbers.",
                "Belastung, Energie, biologisches Alter, Aufgaben und Fokuszeit: Sie bestehen aus denselben Zahlen."),
            tip("scalemass", "Losing weight", "Abnehmen",
                "Weight loss is never rewarded.",
                "Abnehmen wird nie belohnt."),
        ],
        example: both("Good sleep, 8,200 steps a day, regular training, a mood a little above the middle and few meetings with others give Body 80, Mind 68 and Soul 69. Together that is 73.",
                      "Guter Schlaf, 8.200 Schritte am Tag, regelmäßiges Training, eine Stimmung etwas über der Mitte und wenige Treffen ergeben Körper 80, Geist 68 und Seele 69. Zusammen sind das 73."),
        version: "health.v1")
}
