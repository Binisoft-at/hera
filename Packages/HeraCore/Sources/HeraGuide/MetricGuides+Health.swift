import HeraBase

/// The Health Score and its three parts. How they are calculated is in HealthScoreGuide.swift.
extension MetricGuide {
    static let healthScore = MetricGuide(
        .healthScore,
        whatItIs: both("Body, Mind and Soul in one number, from the last six weeks. It shows how things stand, not what you are worth.",
                       "Körper, Geist und Seele in einer Zahl, aus den letzten sechs Wochen. Sie zeigt, wie es steht, nicht, was du wert bist."),
        whyItMatters: both("Single days go up and down. The direction over weeks says more.",
                           "Einzelne Tage schwanken. Die Richtung über Wochen sagt mehr."),
        tipKind: .watch,
        howToImprove: [
            tip("chart.line.uptrend.xyaxis", "The direction", "Die Richtung",
                "Two points up or down are nothing. A line that moves for weeks is.",
                "Zwei Punkte auf oder ab sind nichts. Eine Linie, die sich wochenlang bewegt, schon."),
            tip("circle.hexagongrid", "The three parts", "Die drei Teile",
                "Look at which one has the most room. One small habit there does more than many everywhere.",
                "Schau, wo am meisten Luft nach oben ist. Eine kleine Gewohnheit dort bringt mehr als viele überall."),
            tip("questionmark.circle", "What's missing", "Was noch fehlt",
                "Parts without data have no weight. Each one you add makes the number surer.",
                "Teile ohne Daten haben kein Gewicht. Jeder, den du ergänzt, macht die Zahl sicherer."),
        ],
        howFast: healthPace,
        howHeraGetsIt: both("Calculated on your device from your day scores, Apple Health, your journal, the questionnaire and your lab reports. Body counts 40%, Mind and Soul 30% each.",
                            "Auf deinem Gerät berechnet aus deinen Tageswerten, Apple Health, dem Journal, dem Fragebogen und deinen Laborbefunden. Der Körper zählt 40 %, Geist und Seele je 30 %."),
        goodToKnow: both("The weights are my choice. There is no study that fixes them. Use the number to look at yourself over time and not to compare yourself with others.",
                         "Die Gewichte habe ich gewählt. Keine Studie legt sie fest. Schau mit der Zahl auf dich selbst über die Zeit und vergleich dich nicht mit anderen."),
        sources: [.scoresReview])

    static let bodyScore = MetricGuide(
        .bodyScore,
        whatItIs: both("Sleep, fitness, movement, food, recovery and your body values together.",
                       "Schlaf, Fitness, Bewegung, Essen, Erholung und deine Körperwerte zusammen."),
        whyItMatters: both("These are the things most studies on a long, healthy life look at.",
                           "Das sind die Dinge, die die meisten Studien zu einem langen, gesunden Leben anschauen."),
        howToImprove: [
            tip("moon.fill", "More nights like your good ones", "Mehr Nächte wie deine guten",
                "Your better nights are already there. Two weeks of small changes help.",
                "Deine besseren Nächte gibt es schon. Zwei Wochen mit kleinen Schritten helfen."),
            tip("figure.walk", "2,000 more steps", "2.000 Schritte mehr",
                "About 20 minutes of walking, split up as you like.",
                "Etwa 20 Minuten Gehen, aufgeteilt wie du magst."),
            tip("dumbbell", "Strength twice a week", "Zweimal Kraft pro Woche",
                "Twenty minutes are enough to start.",
                "Zwanzig Minuten reichen für den Anfang."),
        ],
        howFast: healthPace,
        howHeraGetsIt: both("From your Sleep, Recovery and Nutrition scores, your steps and training, and from weight, blood pressure and blood values if you have them.",
                            "Aus deinen Werten für Schlaf, Erholung und Ernährung, deinen Schritten und Trainings, und aus Gewicht, Blutdruck und Blutwerten, wenn du welche hast."),
        goodToKnow: both("Weight loss is never rewarded. Every body mass index between 20 and 25 counts the same.",
                         "Abnehmen wird nie belohnt. Jeder BMI zwischen 20 und 25 zählt gleich."),
        sources: [.stepsReview, .strengthDose, .fitnessAndHealth, .sleepDuration])

    static let mindScore = MetricGuide(
        .mindScore,
        whatItIs: both("How you feel, how much stress your body shows and how much daylight you get.",
                       "Wie du dich fühlst, wie viel Stress dein Körper zeigt und wie viel Tageslicht du bekommst."),
        whyItMatters: both("Mood and stress shape sleep, training and food, and the other way round.",
                           "Stimmung und Stress prägen Schlaf, Training und Essen, und umgekehrt."),
        howToImprove: [
            tip("wind", "Breaks that calm you", "Pausen, die beruhigen",
                "A few minutes, twice a day.",
                "Ein paar Minuten, zweimal am Tag."),
            tip("sun.max.fill", "20 minutes more daylight", "20 Minuten mehr Tageslicht",
                "Best in the morning. Clouds are fine.",
                "Am besten morgens. Wolken machen nichts."),
            tip("face.smiling", "Say how you are", "Sag, wie es dir geht",
                "Your check-in in the morning is the most important number here.",
                "Deine Angaben am Morgen sind hier die wichtigste Zahl."),
        ],
        howFast: healthPace,
        howHeraGetsIt: both("From your check-in and mood, your Stress score and the daylight your watch counts.",
                            "Aus deinen Angaben am Morgen und deiner Stimmung, deinem Stresswert und dem Tageslicht, das deine Uhr zählt."),
        goodToKnow: both("It describes the last weeks and is no test for an illness. If you feel low for longer than two weeks, talk to someone about it.",
                         "Der Wert beschreibt die letzten Wochen und ist kein Test auf eine Krankheit. Geht es dir länger als zwei Wochen nicht gut, rede mit jemandem darüber."),
        sources: [.stressAndHRV, .shortBreaks])

    static let soulScore = MetricGuide(
        .soulScore,
        whatItIs: both("Calm, meaning, people and nature. What counts here is what is good for you.",
                       "Ruhe, Sinn, Menschen und Natur. Hier zählt, was dir guttut."),
        whyItMatters: both("People with good company and something that matters to them live longer on average. That is a link, not proof of a cause.",
                           "Menschen mit guter Gesellschaft und etwas, das ihnen wichtig ist, leben im Schnitt länger. Das ist ein Zusammenhang, kein Beweis für eine Ursache."),
        howToImprove: [
            tip("person.2.fill", "One more meeting a week", "Ein Treffen mehr pro Woche",
                "A walk, a coffee or a long call.",
                "Ein Spaziergang, ein Kaffee oder ein langer Anruf."),
            tip("wind", "Ten quiet minutes, three times", "Dreimal zehn ruhige Minuten",
                "Spread over the week: breathing, sitting or whatever is quiet for you.",
                "Auf die Woche verteilt: atmen, sitzen oder was für dich Ruhe ist."),
            tip("tree", "Once more into the green", "Einmal mehr ins Grüne",
                "Half an hour in a park counts.",
                "Eine halbe Stunde im Park zählt."),
        ],
        howFast: healthPace,
        howHeraGetsIt: both("From your answers in the journal and the questionnaire, and from the quiet minutes in Apple Health.",
                            "Aus deinen Antworten im Journal und im Fragebogen und aus den ruhigen Minuten in Apple Health."),
        goodToKnow: both("This is personal. You decide what counts and can leave out any part or all of it.",
                         "Das ist persönlich. Du entscheidest, was zählt, und kannst jeden Teil oder alles weglassen."),
        sources: [.mindfulness])

    private static let healthPace = both("It moves slowly: after four weeks of a new habit most of the effect is in.",
                                         "Der Wert bewegt sich langsam: Nach vier Wochen mit einer neuen Gewohnheit ist das meiste drin.")
}
