import HeraBase

/// One term in plain words.
public struct GlossaryEntry: SiblingPart, Hashable, Sendable, Identifiable {
    /// Stable code, so a view can link to one entry.
    public var id: String
    public var term: LocalText
    public var text: LocalText
    /// Other words people search for. Not shown.
    public var aliases: [String]
    /// The metrics that open from this entry.
    public var related: [MetricID]
    public var app: SiblingApp?

    public init(_ id: String, _ term: LocalText, _ text: LocalText, aliases: [String] = [], related: [MetricID] = [], app: SiblingApp? = nil) {
        self.id = id
        self.term = term
        self.text = text
        self.aliases = aliases
        self.related = related
        self.app = app
    }

    public static func entry(_ id: String) -> GlossaryEntry? { all.first { $0.id == id } }

    /// In alphabetical order of the current language.
    public static var sorted: [GlossaryEntry] {
        all.shown.sorted { $0.term.text.compare($1.term.text, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedAscending }
    }

    private static func g(_ id: String, _ termEN: String, _ termDE: String, _ en: String, _ de: String,
                          aliases: [String] = [], _ related: [MetricID] = []) -> GlossaryEntry {
        GlossaryEntry(id, both(termEN, termDE), both(en, de), aliases: aliases, related: related)
    }

    public static let all: [GlossaryEntry] = heart + training + night + food + methods + (MetricID.unfinished.contains(.healthScore) ? [] : health)

    private static let heart = [
        g("hrv", "HRV", "HRV", "Heart rate variability: how much the pauses between your heartbeats differ. In calm sleep they differ more. Compare it only with yourself.",
          "Herzratenvariabilität: wie stark sich die Pausen zwischen deinen Herzschlägen unterscheiden. In ruhigem Schlaf tun sie das mehr. Vergleich sie nur mit dir selbst.",
          aliases: ["heart rate variability", "Herzfrequenzvariabilität"], [.hrv]),
        g("rmssd", "RMSSD", "RMSSD", "One way to calculate HRV, from the difference between one heartbeat and the next. It reacts quickly and is common in sleep research.",
          "Eine Art, die HRV zu berechnen, aus dem Unterschied von einem Herzschlag zum nächsten. Sie reagiert schnell und ist in der Schlafforschung üblich.", [.hrv]),
        g("sdnn", "SDNN", "SDNN", "The way Apple calculates HRV: how widely all beats of a short stretch are spread. The numbers are not the same as RMSSD.",
          "Die Art, wie Apple die HRV berechnet: wie breit alle Schläge eines kurzen Abschnitts verteilt sind. Die Zahlen sind nicht dieselben wie bei RMSSD.", [.hrv]),
        g("maxHeartRate", "Maximum heart rate", "Maximalpuls", "The fastest your heart can beat. It falls with age and differs by 10 beats or more between people of the same age.",
          "Der schnellste Puls, den dein Herz schafft. Er sinkt mit dem Alter und unterscheidet sich bei Gleichaltrigen um 10 Schläge oder mehr.",
          aliases: ["max heart rate", "HRmax", "maximale Herzfrequenz"], [.strain, .zones45Minutes]),
        g("heartRateReserve", "Heart rate reserve", "Pulsreserve", "The range between your resting and your maximum heart rate. Zones and Strain are shares of it, so they fit you and not just your age.",
          "Der Bereich zwischen deinem Ruhepuls und deinem Maximalpuls. Zonen und Belastung sind Anteile davon, so passen sie zu dir und nicht nur zu deinem Alter.",
          aliases: ["HRR", "Herzfrequenzreserve"], [.strain, .zones23Minutes]),
        g("zones", "Heart rate zones", "Pulszonen", "Five steps from light to maximum plus a zone 0. They show how hard your heart works.",
          "Fünf Stufen von leicht bis maximal und eine Zone 0. Sie zeigen, wie hart dein Herz arbeitet.",
          aliases: ["zone 2", "Herzfrequenzzonen"], [.zones23Minutes, .zones45Minutes]),
        g("oxygen", "SpO₂", "SpO₂", "Blood oxygen, measured with light through the skin.", "Blutsauerstoff, mit Licht durch die Haut gemessen.",
          aliases: ["spo2", "oxygen saturation", "Sauerstoffsättigung"], [.oxygen]),
        g("arousal", "Activation", "Aktivierung", "How awake and ready your body is: faster pulse, more tension. It comes with stress and with joy, coffee or anticipation.",
          "Wie wach und bereit dein Körper ist: schnellerer Puls, mehr Spannung. Sie kommt bei Stress, aber auch bei Freude, Kaffee oder Vorfreude.",
          aliases: ["arousal", "Anspannung"], [.stress, .daytimeStress]),
        g("dip", "Heart rate dip", "Puls-Absenkung", "How much slower your heart beats at night than by day.", "Wie viel langsamer dein Herz in der Nacht schlägt als am Tag.",
          aliases: ["non-dipping"], [.heartRateDip]),
    ]

    private static let training = [
        g("loadPoints", "Load points", "Belastungspunkte", "The unit behind Strain. Every minute and every hard set brings points. 100 points in a day are a Strain of 63%.",
          "Die Einheit hinter der Belastung. Jede Minute und jeder harte Satz bringt Punkte. 100 Punkte an einem Tag sind 63 % Belastung.",
          aliases: ["LP", "TRIMP", "training impulse"], [.strain, .cardioPoints, .muscularPoints]),
        g("vo2max", "VO₂max", "VO₂max", "The most oxygen your body can use per minute and kilo of body weight. The best-known measure of endurance.",
          "Der meiste Sauerstoff, den dein Körper pro Minute und Kilo Körpergewicht nutzen kann. Das bekannteste Maß für Ausdauer.",
          aliases: ["vo2 max", "cardio fitness", "Cardiofitness"], [.vo2Max]),
        g("met", "MET", "MET", "How many times more energy an activity takes than sitting. Brisk walking is about 3 to 4 MET, running 8 or more.",
          "Wie viel Mal mehr Energie eine Aktivität braucht als Sitzen. Zügiges Gehen sind ungefähr 3 bis 4 MET, Laufen 8 oder mehr.",
          aliases: ["metabolic equivalent", "metabolisches Äquivalent"], [.exerciseMinutes]),
        g("hardSet", "Hard set", "Harter Satz", "A set after which only a few more repetitions would have been possible.", "Ein Satz, nach dem nur noch wenige Wiederholungen möglich gewesen wären.",
          aliases: ["working set", "Arbeitssatz"], [.hardSets]),
        GlossaryEntry("rir", both("Repetitions in reserve", "Wiederholungen in Reserve"),
                      both("How many more repetitions you could have done. 0 means nothing more was possible. George calls it RIR.",
                           "Wie viele Wiederholungen du noch geschafft hättest. 0 heißt, es ging nichts mehr. In George heißt das RIR.", .george,
                           alone: ("How many more repetitions you could have done. 0 means nothing more was possible.",
                                   "Wie viele Wiederholungen du noch geschafft hättest. 0 heißt, es ging nichts mehr.")),
                      aliases: ["RIR", "RPE"], related: [.hardSets, .muscularPoints]),
        g("usualWeek", "Usual week", "Übliche Woche", "Your average training week of the last six weeks before this one. Cardio and muscular load compare with it.",
          "Deine durchschnittliche Trainingswoche aus den sechs Wochen vor dieser. Cardio- und Muskelbelastung vergleichen damit.",
          aliases: ["chronic load", "acute load", "ACWR"], [.cardioLoad, .muscularLoad]),
        g("target", "Today's target", "Ziel für heute", "A suggestion for today's Strain, from your usual training day and your Recovery. Below it is fine.",
          "Ein Vorschlag für die heutige Belastung, aus deinem üblichen Trainingstag und deiner Erholung. Darunter zu bleiben ist in Ordnung.",
          aliases: ["strain target"], [.strain]),
        g("effort", "Effort rating", "Anstrengung", "Your own answer from 1 to 10 to the question how hard a workout was. Simple, and surprisingly useful.",
          "Deine eigene Antwort von 1 bis 10 auf die Frage, wie anstrengend ein Training war. Einfach und erstaunlich nützlich.",
          aliases: ["workout effort", "Trainingsanstrengung"], [.strain, .muscularLoad]),
        g("interval", "Intervals", "Intervalle", "Hard parts and easy parts in turns, for example four minutes fast and three minutes slow.",
          "Harte und leichte Abschnitte im Wechsel, zum Beispiel vier Minuten schnell und drei Minuten langsam.", [.zones45Minutes, .vo2Max]),
    ]

    private static let night = [
        g("rem", "REM sleep", "REM-Schlaf", "The stage with the most vivid dreams. REM stands for rapid eye movement. Most of it comes in the last hours of the night.",
          "Die Phase mit den lebhaftesten Träumen. REM steht für schnelle Augenbewegungen. Der Großteil kommt in den letzten Stunden der Nacht.",
          aliases: ["dream", "Traumschlaf"], [.remMinutes]),
        g("deep", "Deep sleep", "Tiefschlaf", "The calmest stage, mostly in the first half of the night. It gets less with age.",
          "Die ruhigste Phase, meist in der ersten Nachthälfte. Mit dem Alter wird er weniger.", aliases: ["slow wave sleep", "N3"], [.deepMinutes]),
        g("core", "Core sleep", "Kernschlaf", "Apple's word for light sleep. About half of every night.", "Apples Wort für leichten Schlaf. Ungefähr die Hälfte jeder Nacht.",
          aliases: ["light sleep", "Leichtschlaf", "N2"], [.coreMinutes]),
        g("latency", "Sleep latency", "Einschlafdauer", "The time from lights out until you sleep.", "Die Zeit vom Lichtabdrehen bis zum Schlaf.", aliases: ["Einschlaflatenz"], [.sleepLatency]),
        g("efficiency", "Sleep efficiency", "Schlafeffizienz", "The share of your time in bed in which you slept.", "Der Anteil deiner Zeit im Bett, in dem du geschlafen hast.", [.sleepEfficiency]),
        g("sleepNeed", "Sleep need", "Schlafbedarf", "How much sleep would do you good tonight. It depends on you, your day and the nights before.",
          "Wie viel Schlaf dir heute Nacht guttun würde. Das hängt von dir, deinem Tag und den Nächten davor ab.", [.sleepNeed]),
        g("sleepDebt", "Sleep debt", "Schlafrückstand", "Sleep you missed in the last 14 nights. Newer nights weigh more, and you can pay it back.",
          "Schlaf, der dir aus den letzten 14 Nächten fehlt. Neuere Nächte zählen mehr, und du kannst ihn nachholen.", aliases: ["sleep deficit", "Schlafdefizit", "Schlafschuld"], [.sleepBank]),
        g("regularity", "Sleep regularity", "Schlafrhythmus", "How similar your sleep times are from one day to the next. 100 would be the same every day.",
          "Wie ähnlich deine Schlafzeiten von einem Tag zum nächsten sind. 100 wäre jeden Tag gleich.", aliases: ["SRI", "sleep regularity index"], [.sleepRegularity]),
        g("bodyClock", "Body clock", "Innere Uhr", "Your inner rhythm of about 24 hours. Morning light sets it.", "Dein innerer Rhythmus von ungefähr 24 Stunden. Licht am Morgen stellt ihn.",
          aliases: ["circadian rhythm", "zirkadianer Rhythmus", "chronotype", "Chronotyp"], [.bedtime, .wakeTime, .daylight]),
        g("sleepFocus", "Sleep Focus", "Fokus Schlafen", "A mode on iPhone and Apple Watch for the night. Without it the watch writes no wrist temperature.",
          "Ein Modus auf iPhone und Apple Watch für die Nacht. Ohne ihn schreibt die Uhr keine Handgelenktemperatur.", aliases: ["sleep mode"], [.wristTemperature]),
    ]

    private static let food = [
        g("macros", "Macros", "Makros", "Short for macronutrients: protein, carbs and fat. They bring the energy in your food.",
          "Kurz für Makronährstoffe: Eiweiß, Kohlenhydrate und Fett. Sie bringen die Energie in deinem Essen.", aliases: ["macronutrients", "Makronährstoffe"], [.macroBalance, .protein, .carbs, .fat]),
        g("fibre", "Fibre", "Ballaststoffe", "Parts of plants you don't digest. They feed the bacteria in your gut.", "Pflanzenteile, die du nicht verdaust. Sie füttern die Bakterien in deinem Darm.",
          aliases: ["fiber", "roughage"], [.fiber]),
        g("addedSugar", "Added sugar", "Zugesetzter Zucker", "Sugar put into food, plus the sugar in honey and juice. The sugar in whole fruit and milk doesn't belong to it.",
          "Zucker, der ins Essen gemischt wird, dazu der in Honig und Saft. Der Zucker in ganzem Obst und Milch gehört nicht dazu.", aliases: ["free sugar", "freier Zucker"], [.sugar]),
        g("saturated", "Saturated fat", "Gesättigte Fette", "The mostly firm fats in butter, cheese, meat and coconut.", "Die meist festen Fette in Butter, Käse, Fleisch und Kokos.", [.saturatedFat]),
        g("halfLife", "Half-life", "Halbwertszeit", "The time after which half of a substance is gone. For caffeine about 5 hours, with a range of roughly 2 to 9 from person to person.",
          "Die Zeit, nach der die Hälfte eines Stoffs abgebaut ist. Bei Koffein ungefähr 5 Stunden, je nach Mensch etwa 2 bis 9.", [.caffeine]),
        g("cgm", "Glucose sensor", "Glukosesensor", "A small sensor on the arm that measures sugar in the tissue every few minutes.", "Ein kleiner Sensor am Arm, der alle paar Minuten den Zucker im Gewebe misst.",
          aliases: ["CGM", "continuous glucose monitor"], [.glucoseAverage, .glucoseFasting, .glucoseInRange, .glucoseVariability]),
        g("netEnergy", "Net energy", "Energiebilanz", "Eaten minus burned.", "Gegessen minus verbraucht.", aliases: ["calorie deficit", "Kaloriendefizit"], [.netEnergy]),
    ]

    private static let methods = [
        g("baseline", "Your normal", "Dein Normal", "What is usual for you, learned from your last 60 days. Hera compares you with yourself and not with others.",
          "Was bei dir üblich ist, gelernt aus deinen letzten 60 Tagen. Hera vergleicht dich mit dir selbst und nicht mit anderen.",
          aliases: ["baseline", "Basiswert", "Ausgangswert"], [.recovery, .hrv]),
        g("usualRange", "Usual range", "Üblicher Bereich", "The band around your normal. About 87 of 100 ordinary days lie inside. Outside means different, not bad.",
          "Das Band um dein Normal. Ungefähr 87 von 100 gewöhnlichen Tagen liegen darin. Außerhalb heißt anders, nicht schlecht.",
          aliases: ["normal range", "Normalbereich"], [.hrv, .sleepingHeartRate, .respiratoryRate, .wristTemperature]),
        g("median", "Middle value", "Mittlerer Wert", "Sort all values and take the one in the middle. One outlier then changes nothing. The technical word is median.",
          "Alle Werte der Reihe nach, und der in der Mitte zählt. So ändert ein Ausreißer nichts. Das Fachwort ist Median.", aliases: ["median"]),
        g("confidence", "Confidence", "Sicherheit", "How much Hera trusts its own number. It is lower when data are missing or estimated.",
          "Wie sehr Hera der eigenen Zahl traut. Sie ist niedriger, wenn Daten fehlen oder geschätzt sind.", aliases: ["accuracy", "Genauigkeit"], [.biologicalAge]),
        g("calibrating", "Calibrating", "Lernphase", "The first days or weeks in which Hera gets to know your normal. Numbers can jump a little in that time.",
          "Die ersten Tage oder Wochen, in denen Hera dein Normal kennenlernt. In dieser Zeit können Zahlen etwas springen."),
        g("pattern", "Pattern", "Muster", "Two things that often go along with each other in your data. That doesn't show that one brings about the other.",
          "Zwei Dinge, die in deinen Daten oft gemeinsam auftreten. Das zeigt noch nicht, dass das eine vom anderen kommt.", aliases: ["correlation", "Korrelation", "Zusammenhang"]),
        g("phenoAge", "PhenoAge", "PhenoAge", "A published formula that turns nine blood values and your age into an age. Hera uses it for the blood part of Biological Age.",
          "Eine veröffentlichte Formel, die aus neun Blutwerten und deinem Alter ein Alter berechnet. Hera nutzt sie für den Blutteil des biologischen Alters.",
          aliases: ["blood age", "Blutalter", "Levine"], [.biologicalAge]),
        g("pace", "Pace of ageing", "Tempo", "Where your habits are moving in Biological Age. 1.0× means with the calendar. It needs at least 12 weeks.",
          "Wohin sich deine Gewohnheiten im biologischen Alter bewegen. 1,0× heißt mit dem Kalender. Es braucht mindestens 12 Wochen.", aliases: ["ageing", "Alterungstempo"], [.biologicalAge]),
        g("referenceRange", "Reference range", "Referenzbereich", "The range printed on your lab report. It comes from your lab and wins over any general range.",
          "Der Bereich auf deinem Laborbefund. Er kommt aus deinem Labor und gilt vor jedem allgemeinen Bereich.", aliases: ["normal values", "Normwert"]),
        g("crp", "CRP", "CRP", "A blood value that rises with inflammation, even with a cold. It is best measured when you are well.",
          "Ein Blutwert, der bei Entzündungen steigt, auch bei einer Verkühlung. Am besten misst man ihn, wenn du gesund bist.", aliases: ["C-reactive protein", "C-reaktives Protein"], [.biologicalAge]),
        g("hba1c", "HbA1c", "HbA1c", "Long-term sugar: it shows your average blood sugar of the last two to three months.",
          "Langzeitzucker: Er zeigt deinen durchschnittlichen Blutzucker der letzten zwei bis drei Monate.", aliases: ["long-term glucose", "Langzeitblutzucker"], [.biologicalAge, .glucoseAverage]),
        g("ldl", "LDL and ApoB", "LDL und ApoB", "Values for the particles that carry cholesterol to your vessels. Lower goes along with fewer heart problems.",
          "Werte für die Teilchen, die Cholesterin zu deinen Gefäßen bringen. Niedriger geht mit weniger Herzproblemen einher.", aliases: ["cholesterol", "Cholesterin", "apolipoprotein"], [.biologicalAge, .saturatedFat]),
        g("engineVersion", "Version of a score", "Version eines Werts", "When Hera changes how a score is calculated, its version changes too. Earlier days are then calculated again, so that you can compare them.",
          "Ändert Hera die Berechnung eines Werts, ändert sich auch seine Version. Frühere Tage werden dann neu berechnet, damit du sie vergleichen kannst."),
        GlossaryEntry("powerHour", both("Power hour", "Power-Hour"),
                      both("Theo's unit for focused work: 50 minutes on one thing.", "Theos Einheit für konzentriertes Arbeiten: 50 Minuten an einer Sache."),
                      related: [.focusUnits], app: .theo),
    ]

    private static let health = [
        g("pillar", "Pillar", "Säule", "One of the three parts of the Health Score: Body, Mind and Soul. Each has its own number from 0 to 100.",
          "Einer der drei Teile des Health Score: Körper, Geist und Seele. Jeder hat eine eigene Zahl von 0 bis 100.",
          aliases: ["Body", "Mind", "Soul", "Körper", "Geist", "Seele"], [.healthScore, .bodyScore, .mindScore, .soulScore]),
        g("coverage", "Coverage", "Abdeckung", "How much of a score is known. What is missing has no weight and is never counted as zero.",
          "Wie viel von einem Wert bekannt ist. Was fehlt, hat kein Gewicht und zählt nie als null.",
          aliases: ["missing data", "fehlende Daten"], [.healthScore]),
    ]
}
