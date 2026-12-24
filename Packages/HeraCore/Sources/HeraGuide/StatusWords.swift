import HeraBase

/// One word Hera shows next to a number, with the range it stands for.
public struct StatusWord: Hashable, Sendable, Identifiable {
    public var word: LocalText
    /// nil where the word isn't tied to a range of numbers.
    public var range: LocalText?
    public var meaning: LocalText

    public init(_ word: LocalText, range: LocalText? = nil, _ meaning: LocalText) {
        self.word = word
        self.range = range
        self.meaning = meaning
    }

    public var id: String { word.en }
}

/// Every list of status words in the app. The engines' modules decide which word applies; the words here are the same ones.
public enum StatusTopic: String, CaseIterable, Sendable, Identifiable {
    case strain, recovery, sleep, stress, energy, nutrition
    case usualRange, usualTime, trainingLoad, weeklySets, muscleFreshness, vo2Max, heartRateRecovery, bloodPressure
    case sleepBank, sleepRegularity, health, confidence, biologicalAgeConfidence, scoreState

    /// Without the words of numbers that nothing calculates yet, and without the sets of a week for people who don't have George. The freshness
    /// stays for everybody: the page of a run or a tennis match shows it too.
    public static var shown: [StatusTopic] {
        allCases.filter { topic in
            switch topic {
            case .health: !MetricID.unfinished.contains(.healthScore)
            case .weeklySets: SiblingApps.knows(.george)
            default: true
            }
        }
    }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .strain: MetricID.strain.title
        case .recovery: MetricID.recovery.title
        case .sleep: MetricID.sleepScore.title
        case .stress: MetricID.stress.title
        case .energy: MetricID.energy.title
        case .nutrition: MetricID.nutrition.title
        case .usualRange: tr("Your usual range", "Dein üblicher Bereich")
        case .usualTime: tr("Your usual time", "Deine übliche Zeit")
        case .trainingLoad: tr("Training load", "Trainingsbelastung")
        case .weeklySets: tr("Sets per week", "Sätze pro Woche")
        case .muscleFreshness: tr("Muscle freshness", "Muskelfrische")
        case .vo2Max: MetricID.vo2Max.title
        case .heartRateRecovery: MetricID.heartRateRecovery.title
        case .bloodPressure: tr("Blood pressure at home", "Blutdruck daheim")
        case .sleepBank: MetricID.sleepBank.title
        case .sleepRegularity: MetricID.sleepRegularity.title
        case .health: MetricID.healthScore.title
        case .confidence: tr("How sure a number is", "Wie sicher eine Zahl ist")
        case .biologicalAgeConfidence: tr("How sure Biological Age is", "Wie sicher das biologische Alter ist")
        case .scoreState: tr("Why a number is missing or lighter", "Warum eine Zahl fehlt oder blasser ist")
        }
    }

    /// The words that explain a metric's own scale. nil for metrics without one.
    public static func topic(for metric: MetricID) -> StatusTopic? {
        switch metric {
        case .strain: .strain
        case .recovery: .recovery
        case .sleepScore: .sleep
        case .stress, .daytimeStress, .sleepStress: .stress
        case .energy: .energy
        case .nutrition: .nutrition
        case .biologicalAge: .biologicalAgeConfidence
        case .healthScore, .bodyScore, .mindScore, .soulScore: .health
        case .cardioLoad, .muscularLoad: .trainingLoad
        case .hardSets: .weeklySets
        case .vo2Max: .vo2Max
        case .heartRateRecovery: .heartRateRecovery
        case .systolic, .diastolic: .bloodPressure
        case .sleepBank: .sleepBank
        case .sleepRegularity: .sleepRegularity
        case .bedtime, .wakeTime: .usualTime
        default: metric.info.hasUsualRange ? .usualRange : nil
        }
    }

    public var words: [StatusWord] {
        switch self {
        case .strain: Self.strainWords
        case .recovery: Self.recoveryWords
        case .sleep: Self.sleepWords
        case .stress: Self.stressWords
        case .energy: Self.energyWords
        case .nutrition: Self.nutritionWords
        case .usualRange: Self.usualRangeWords
        case .usualTime: Self.usualTimeWords
        case .trainingLoad: Self.loadWords
        case .weeklySets: Self.setWords
        case .muscleFreshness: Self.freshnessWords
        case .vo2Max: Self.vo2MaxWords
        case .heartRateRecovery: Self.heartRateRecoveryWords
        case .bloodPressure: Self.pressureWords
        case .sleepBank: Self.bankWords
        case .sleepRegularity: Self.regularityWords
        case .health: Self.healthWords
        case .confidence: Self.confidenceWords
        case .biologicalAgeConfidence: Self.bioWords
        case .scoreState: Self.stateWords
        }
    }

    private static func w(_ en: String, _ de: String, _ rangeEN: String, _ rangeDE: String,
                          _ meaningEN: String, _ meaningDE: String) -> StatusWord {
        StatusWord(both(en, de), range: rangeEN.isEmpty ? nil : both(rangeEN, rangeDE), both(meaningEN, meaningDE))
    }

    private static func w(_ en: String, _ de: String, _ rangeEN: String, _ rangeDE: String, _ meaningEN: String, _ meaningDE: String,
                          _ app: SiblingApp, alone: (en: String, de: String)) -> StatusWord {
        StatusWord(both(en, de), range: both(rangeEN, rangeDE), both(meaningEN, meaningDE, app, alone: alone))
    }

    private static let strainWords = [
        w("Light", "Leicht", "Below 25%", "Unter 25 %", "A quiet day. Good for resting.", "Ein ruhiger Tag. Gut zum Ausruhen."),
        w("Moderate", "Moderat", "25 to 49%", "25 bis 49 %", "An active day or an easy workout.", "Ein aktiver Tag oder ein lockeres Training."),
        w("High", "Hoch", "50 to 74%", "50 bis 74 %", "A real training day.", "Ein richtiger Trainingstag."),
        w("Very high", "Sehr hoch", "From 75%", "Ab 75 %", "A very demanding day, such as a long race. Plan rest afterwards.",
          "Ein sehr fordernder Tag, zum Beispiel ein langer Bewerb. Plan danach Ruhe ein."),
    ]

    private static let recoveryWords = [
        w("Low", "Niedrig", "0 to 33%", "0 bis 33 %", "Your night was clearly less restful than usual for you. An easy day fits.",
          "Deine Nacht war deutlich weniger erholsam als sonst bei dir. Ein leichter Tag passt."),
        w("Medium", "Mittel", "34 to 66%", "34 bis 66 %", "About your normal. An ordinary night gives 60%.", "Ungefähr dein Normal. Eine gewöhnliche Nacht ergibt 60 %."),
        w("High", "Hoch", "67 to 100%", "67 bis 100 %", "Better than usual for you. A good day for something hard.",
          "Besser als sonst bei dir. Ein guter Tag für etwas Anstrengendes."),
    ]

    private static let sleepWords = [
        w("Excellent", "Ausgezeichnet", "From 85%", "Ab 85 %", "Long enough, calm and at the right time.", "Lang genug, ruhig und zur richtigen Zeit."),
        w("Good", "Gut", "70 to 84%", "70 bis 84 %", "A good night with room in one part.", "Eine gute Nacht mit Luft in einem Teil."),
        w("Fair", "Mittel", "55 to 69%", "55 bis 69 %", "Something was missing, usually length or calm.", "Etwas hat gefehlt, meist Dauer oder Ruhe."),
        w("Low", "Niedrig", "Below 55%", "Unter 55 %", "A short or restless night. It happens to everyone.", "Eine kurze oder unruhige Nacht. Das kommt bei jedem vor."),
    ]

    private static let stressWords = [
        w("Low", "Niedrig", "0 to 33", "0 bis 33", "Your body was calm. Sitting quietly is about 25.", "Dein Körper war ruhig. Ruhiges Sitzen liegt bei ungefähr 25."),
        w("Medium", "Mittel", "34 to 66", "34 bis 66", "More activated than in your calm state.", "Aktivierter als in deinem ruhigen Zustand."),
        w("High", "Hoch", "67 to 100", "67 bis 100", "Clearly activated while you weren't moving. Joy and coffee can be the reason too.",
          "Deutlich aktiviert, ohne dass du dich bewegt hast. Auch Freude oder Kaffee können der Grund sein."),
    ]

    private static let energyWords = [
        w("Low", "Niedrig", "0 to 33%", "0 bis 33 %", "Little is left. Normal in the evening.", "Es ist wenig übrig. Am Abend ist das normal."),
        w("Medium", "Mittel", "34 to 66%", "34 bis 66 %", "Enough for everyday life. Choose what matters.", "Genug für den Alltag. Such dir aus, was wichtig ist."),
        w("High", "Hoch", "67 to 100%", "67 bis 100 %", "A full tank. The right time for something hard.", "Ein voller Tank. Die richtige Zeit für etwas Schweres."),
    ]

    private static let nutritionWords = [
        w("Excellent", "Ausgezeichnet", "From 80", "Ab 80", "Very close to what health organisations advise.", "Sehr nahe an dem, was Gesundheitsorganisationen empfehlen."),
        w("Good", "Gut", "65 to 79", "65 bis 79", "Better than a usual mixed diet.", "Besser als gewöhnliche Mischkost."),
        w("Fair", "Mittel", "50 to 64", "50 bis 64", "A usual mixed diet lies here.", "Hier liegt gewöhnliche Mischkost."),
        w("Room to grow", "Luft nach oben", "Below 50", "Unter 50", "One or two swaps make a large difference here.", "Ein bis zwei Tauschideen machen hier viel aus."),
    ]

    private static let usualRangeWords = [
        w("Normal", "Normal", "", "", "Inside your usual range. About 87 of 100 ordinary days lie there.",
          "In deinem üblichen Bereich. Ungefähr 87 von 100 gewöhnlichen Tagen liegen dort."),
        w("Lower", "Niedriger", "", "", "Below your usual range. Blue means favourable, orange means worth a look. Neither is an alarm.",
          "Unter deinem üblichen Bereich. Blau heißt günstig, bei Orange lohnt sich ein Blick. Beides ist kein Alarm."),
        w("Higher", "Höher", "", "", "Above your usual range. Blue means favourable, orange means worth a look. Neither is an alarm.",
          "Über deinem üblichen Bereich. Blau heißt günstig, bei Orange lohnt sich ein Blick. Beides ist kein Alarm."),
        w("Calibrating", "Lernt noch", "", "", "Hera needs at least 7 values to know what is usual for you.",
          "Hera braucht mindestens 7 Werte, um zu wissen, was bei dir üblich ist."),
        w("No data", "Keine Daten", "", "", "Nothing was recorded, or Hera may not read it.", "Es wurde nichts aufgezeichnet, oder Hera darf es nicht lesen."),
    ]

    private static let usualTimeWords = [
        w("Normal", "Normal", "", "", "Inside the hours that are usual for you.", "In den Stunden, die bei dir üblich sind."),
        w("Earlier", "Früher", "", "", "Before your usual time. That says different, not bad.", "Vor deiner üblichen Zeit. Das heißt anders, nicht schlecht."),
        w("Later", "Später", "", "", "After your usual time. That says different, not bad.", "Nach deiner üblichen Zeit. Das heißt anders, nicht schlecht."),
        w("Calibrating", "Lernt noch", "", "", "Hera needs at least 7 nights to know what is usual for you.",
          "Hera braucht mindestens 7 Nächte, um zu wissen, was bei dir üblich ist."),
    ]

    private static let loadWords = [
        w("Productive", "Aufbauend", "", "", "A bit more than your usual week.", "Etwas mehr als deine übliche Woche."),
        w("Maintaining", "Stabil", "", "", "About your usual week. It keeps what you have.", "Ungefähr deine übliche Woche. Sie hält, was du hast."),
        w("Easing off", "Leichtere Woche", "", "", "Less than usual for some days. Fine now and then.", "Seit ein paar Tagen weniger als üblich. Ab und zu passt das."),
        w("Peaking", "In Topform", "", "", "Lighter after a hard block, and your Recovery is up.", "Leichter nach einem harten Block, und deine Erholung ist gut."),
        w("Detraining", "Wenig Training", "", "", "Well below your usual for more than a week.", "Seit mehr als einer Woche deutlich weniger als üblich."),
        w("High", "Hoch", "More than 1.3 times", "Mehr als das 1,3-Fache", "Much more than your usual week.", "Viel mehr als deine übliche Woche."),
        w("Overreaching", "Sehr viel auf einmal", "", "", "Much more than usual, and your Recovery is lower. Easier days now do you good.",
          "Viel mehr als üblich, und deine Erholung ist niedriger. Leichtere Tage tun dir jetzt gut."),
        w("Calibrating", "Lernphase", "", "", "Hera needs 21 days to know your usual week.", "Hera braucht 21 Tage, um deine übliche Woche zu kennen."),
        w("Paused", "Pausiert", "", "", "You marked yourself as sick. Training can wait.", "Du hast dich als krank eingetragen. Das Training kann warten."),
        w("Not enough data", "Zu wenig Daten", "", "", "Too few days with a watch this week.", "Zu wenige Tage mit Uhr in dieser Woche."),
    ]

    private static let setWords = [
        w("Below minimum", "Unter dem Minimum", "Fewer than 4", "Weniger als 4", "Little for this muscle. A start would be 4 to 6 sets.",
          "Wenig für diesen Muskel. Ein Anfang wären 4 bis 6 Sätze."),
        w("Building", "Im Aufbau", "From 4", "Ab 4", "Enough for progress, still below your target.", "Genug für Fortschritt, noch unter deinem Ziel."),
        w("On target", "Im Zielbereich", "Usually 10 to 16", "Meist 10 bis 16", "Your target range from George.", "Dein Zielbereich aus George.", .george,
          alone: ("The usual target range for one week.", "Der übliche Zielbereich für eine Woche.")),
        w("High", "Viel", "Above the target", "Über dem Ziel", "More than planned. Extra sets bring less from here on.",
          "Mehr als geplant. Ab hier bringen weitere Sätze weniger."),
    ]

    private static let freshnessWords = [
        w("Recovered", "Erholt", "From 80%", "Ab 80 %", "Ready for the next hard session.", "Bereit für die nächste harte Einheit."),
        w("Recovering", "Erholt sich", "40 to 79%", "40 bis 79 %", "Easy work is fine. Large muscles need about two days.", "Leichte Arbeit geht. Große Muskeln brauchen ungefähr zwei Tage."),
        w("Depleted", "Erschöpft", "Below 40%", "Unter 40 %", "Trained hard not long ago. Train something else today.", "Vor Kurzem hart trainiert. Trainier heute etwas anderes."),
    ]

    private static let vo2MaxWords = [
        w("Superior", "Überragend", "Top 5%", "Beste 5 %", "Higher than 95% of people your age and sex.", "Höher als bei 95 % der Menschen in deinem Alter und Geschlecht."),
        w("Excellent", "Ausgezeichnet", "Top 20%", "Beste 20 %", "Clearly above average.", "Klar über dem Durchschnitt."),
        w("Good", "Gut", "Above average", "Über dem Durchschnitt", "Better than most people your age.", "Besser als die meisten in deinem Alter."),
        w("Fair", "Mittel", "Around average", "Rund um den Durchschnitt", "Typical for your age.", "Typisch für dein Alter."),
        w("Below average", "Unter dem Durchschnitt", "", "", "Here training makes the largest difference.", "Hier bringt Training den größten Unterschied."),
        w("Low", "Niedrig", "Lowest 20%", "Unterste 20 %", "Start gently. Even brisk walks bring a lot.", "Fang sanft an. Schon zügiges Gehen bringt viel."),
    ]

    private static let heartRateRecoveryWords = [
        w("Excellent", "Ausgezeichnet", "From 40", "Ab 40", "Your pulse falls very quickly.", "Dein Puls fällt sehr schnell."),
        w("Very good", "Sehr gut", "25 to 39", "25 bis 39", "Typical for trained people.", "Typisch für Trainierte."),
        w("Good", "Gut", "18 to 24", "18 bis 24", "A healthy fall.", "Ein guter Abfall."),
        w("Fair", "Mittel", "13 to 17", "13 bis 17", "There is room. Endurance training helps.", "Da ist Luft. Ausdauertraining hilft."),
        w("Low", "Niedrig", "Up to 12", "Bis 12", "One low value means little. Mention it to your doctor if it stays there.",
          "Ein niedriger Wert sagt wenig. Bleibt er dort, erwähn es beim Arztbesuch."),
    ]

    /// From lowest to highest: the home limits of the European guideline of 2024. `BloodPressureLevel` takes its words from here.
    private static let pressureWords = [
        w("Not elevated", "Nicht erhöht", "Below 120 and below 70", "Unter 120 und unter 70", "Nothing to do. Measure again now and then.",
          "Nichts zu tun. Miss ab und zu wieder."),
        w("Elevated", "Erhöht", "120 to 134 or 70 to 84", "120 bis 134 oder 70 bis 84", "Very common. Movement, less salt and less alcohol help. Keep an eye on it.",
          "Sehr verbreitet. Bewegung, weniger Salz und weniger Alkohol helfen. Behalt ihn im Blick."),
        w("High", "Hoch", "From 135 or from 85", "Ab 135 oder ab 85", "Show your readings to a doctor, even if you feel well.",
          "Zeig deine Messungen einer Ärztin oder einem Arzt, auch wenn du dich gut fühlst."),
    ]

    private static let bankWords = [
        w("A little ahead", "Etwas im Plus", "", "", "You slept a little more than you need in the last nights.", "Du hast in den letzten Nächten etwas mehr geschlafen, als du brauchst."),
        w("Balanced", "Ausgeglichen", "Around 0", "Um 0", "You slept what you need.", "Du hast geschlafen, was du brauchst."),
        w("A little debt", "Wenig Rückstand", "Less than 2 h", "Weniger als 2 h", "Two or three slightly earlier nights make up for it.", "Zwei, drei etwas frühere Nächte gleichen das aus."),
        w("Some debt", "Etwas Rückstand", "2 to 5 h", "2 bis 5 h", "Go to bed a little earlier for some nights.", "Geh ein paar Nächte lang etwas früher ins Bett."),
        w("A lot of debt", "Viel Rückstand", "More than 5 h", "Mehr als 5 h", "Several earlier nights help more than one long one.", "Mehrere frühere Nächte helfen mehr als eine lange."),
    ]

    private static let regularityWords = [
        w("Very regular", "Sehr regelmäßig", "From 87", "Ab 87", "More regular than about three quarters of people.", "Regelmäßiger als bei ungefähr drei Viertel der Menschen."),
        w("Regular", "Regelmäßig", "80 to 86", "80 bis 86", "Around the middle of all people.", "Rund um die Mitte aller Menschen."),
        w("Somewhat irregular", "Etwas unregelmäßig", "70 to 79", "70 bis 79", "A steadier wake-up time would help.", "Eine festere Aufwachzeit würde helfen."),
        w("Irregular", "Unregelmäßig", "Below 70", "Unter 70", "Typical for shift work, travel or very different weekends.",
          "Typisch bei Schichtarbeit, auf Reisen oder bei ganz anderen Wochenenden."),
    ]

    /// The words of `HealthWord`. They say where the number stands, never how healthy someone is.
    private static let healthWords = [
        w("Strong", "Stark", "From 85", "Ab 85", "Nearly everything I know about is in a good place.", "Fast alles, was ich kenne, steht gut da."),
        w("Stable", "Stabil", "70 to 84", "70 bis 84", "Most of it is in place, with room in some parts.", "Das meiste passt, in einigen Teilen ist noch Luft."),
        w("Mixed", "Gemischt", "50 to 69", "50 bis 69", "Some parts are going well, others less. That is common.", "Manches läuft gut, anderes weniger. So geht es vielen."),
        w("Room to grow", "Luft nach oben", "Below 50", "Unter 50", "Several parts have room. One small step is enough to begin with.",
          "In mehreren Teilen ist Luft. Für den Anfang reicht ein kleiner Schritt."),
    ]

    private static let confidenceWords = Confidence.allCases.reversed().map { level -> StatusWord in
        switch level {
        case .high: w("Good", "Gut", "", "", "Everything important was measured.", "Alles Wichtige wurde gemessen.")
        case .medium: w("Fair", "Mittel", "", "", "Something was missing or estimated. The direction is right.", "Etwas hat gefehlt oder wurde geschätzt. Die Richtung stimmt.")
        case .low: w("Rough estimate", "Grobe Schätzung", "", "", "Much was estimated. Take the number with a pinch of salt.",
                     "Vieles wurde geschätzt. Nimm die Zahl nicht zu genau.")
        }
    }

    private static let bioWords = [
        w("High", "Hoch", "From 80%", "Ab 80 %", "Watch, answers and fresh blood values are there.", "Uhr, Antworten und frische Blutwerte sind da."),
        w("Good", "Gut", "60 to 79%", "60 bis 79 %", "Most items are known.", "Die meisten Punkte sind bekannt."),
        w("Fair", "Mittel", "40 to 59%", "40 bis 59 %", "Typical with watch and answers alone. Blood values make it surer.", "Typisch nur mit Uhr und Antworten. Blutwerte machen es sicherer."),
        w("Too low", "Zu niedrig", "Below 40%", "Unter 40 %", "No number, because it would be a guess.", "Keine Zahl, denn sie wäre geraten."),
    ]

    private static let stateWords = [
        w("Final", "Endgültig", "", "", "The day is over and everything is counted.", "Der Tag ist vorbei und alles ist gezählt."),
        w("Provisional", "Vorläufig", "", "", "The day is still running, so the number can change.", "Der Tag läuft noch, darum kann sich die Zahl ändern."),
        w("Learning", "Lernphase", "", "", "There is a number, but Hera is still getting to know your normal.", "Es gibt eine Zahl, aber Hera lernt dein Normal noch kennen."),
        w("Not yet", "Noch nicht", "", "", "A few more nights or days are needed. Hera shows how many.", "Es fehlen noch ein paar Nächte oder Tage. Hera zeigt, wie viele."),
        w("Partly", "Teilweise", "", "", "One input was missing. The others count more.", "Eine Angabe hat gefehlt. Die anderen zählen mehr."),
        w("In the morning", "Am Morgen", "", "", "The night isn't over yet, so Sleep and Recovery wait. From five on they count with what is there.",
          "Die Nacht läuft noch, darum warten Schlaf und Erholung. Ab fünf Uhr zählt, was da ist."),
        w("No data", "Keine Daten", "", "", "Nothing was recorded or Hera may not read it. Hera never guesses a number.",
          "Es wurde nichts aufgezeichnet, oder Hera darf es nicht lesen. Hera erfindet nie eine Zahl."),
    ]
}
