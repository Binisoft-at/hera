import HeraBase

/// One ingredient of a score and how much it counts.
public struct ScorePart: SiblingPart, Hashable, Sendable, Identifiable {
    /// The same code as the `ScoreDriver.id` where a driver of that name exists, so a view can link both.
    public var id: String
    public var title: LocalText
    /// Points of 100. nil where the part works differently, for example by subtracting only.
    public var weight: Int?
    public var text: LocalText
    public var app: SiblingApp?

    public init(_ id: String, _ title: LocalText, weight: Int?, _ text: LocalText, app: SiblingApp? = nil) {
        self.id = id
        self.title = title
        self.weight = weight
        self.text = text
        self.app = app
    }
}

/// How a score is made, step by step, in words a person without maths can follow.
public struct ScoreGuide: Hashable, Sendable, Identifiable {
    public var id: MetricID
    /// The one question the score answers.
    public var question: LocalText
    /// In the order they are calculated.
    public var steps: [GuideTip]
    public var parts: [ScorePart]
    /// What a reader may expect in the score but won't find, each with the reason.
    public var notIncluded: [GuideTip]
    public var example: LocalText
    /// The engine this text describes. If it differs from `ScoreResult.engine`, the text needs an update.
    public var version: String

    public init(_ id: MetricID, question: LocalText, steps: [GuideTip], parts: [ScorePart], notIncluded: [GuideTip],
                example: LocalText, version: String) {
        self.id = id
        self.question = question
        self.steps = steps
        self.parts = parts
        self.notIncluded = notIncluded
        self.example = example
        self.version = version
    }

    /// "Version strain.v1", small at the end of the page.
    public var versionText: String { "Version \(version)" }

    /// The six scores, Biological Age and the Health Score, in the order of the app.
    public static let all: [ScoreGuide] = ScoreKind.allCases.map { guide(for: $0) } + [biologicalAge, healthScore]

    public static func guide(for kind: ScoreKind) -> ScoreGuide {
        switch kind {
        case .strain: strain
        case .recovery: recovery
        case .sleep: sleep
        case .stress: stress
        case .energy: energy
        case .nutrition: nutrition
        }
    }

    /// nil for metrics that are not a score.
    public static func guide(for metric: MetricID) -> ScoreGuide? {
        all.first { $0.id == metric }
    }

    /// Shown on every page about scores.
    public static let honesty = both(
        "Hera's scores are estimates made with care from published research. They are not clinically validated and no medical device. No maker of such scores has published a full validation yet.",
        "Hera-Werte sind sorgfältige Schätzungen auf Basis veröffentlichter Forschung. Sie sind nicht klinisch geprüft und kein Medizinprodukt. Auch kein anderer Hersteller solcher Werte hat bisher eine vollständige Prüfung veröffentlicht.")

    // MARK: Strain

    static let strain = ScoreGuide(
        .strain,
        question: both("How much did your heart and muscles work today?", "Wie viel haben dein Herz und deine Muskeln heute gearbeitet?"),
        steps: [
            tip("heart", "Your range", "Dein Bereich",
                "Hera takes the range between your resting and your maximum heart rate. The maximum comes from your age and your hardest workouts, or from a test you enter.",
                "Hera nimmt den Bereich zwischen deinem Ruhepuls und deinem Maximalpuls. Der Maximalpuls kommt aus deinem Alter und deinen härtesten Trainings, oder aus einem Test, den du einträgst."),
            tip("clock", "Every minute", "Jede Minute",
                "Each minute with a raised pulse and movement gets points. Below 15% of your range there are none, and hard minutes get many more than easy ones.",
                "Jede Minute mit erhöhtem Puls und Bewegung bekommt Punkte. Unter 15 % deines Bereichs gibt es keine, und harte Minuten bekommen viel mehr als leichte."),
            tip("dumbbell", "Every hard set", "Jeder harte Satz",
                "A hard set in the gym brings 4 points, multiplied by effort and muscle size. Warm-up sets count a quarter.",
                "Ein harter Satz im Krafttraining bringt 4 Punkte, mal Anstrengung und Größe des Muskels. Aufwärmsätze zählen ein Viertel."),
            tip("sum", "From points to percent", "Von Punkten zu Prozent",
                "All points of the day are added up. 100 points are 63%, 200 points are 86%. You come ever closer to 100% but never beyond.",
                "Alle Punkte des Tages werden zusammengezählt. 100 Punkte sind 63 %, 200 Punkte sind 86 %. Du kommst 100 % immer näher, aber nie darüber."),
            tip("arrow.left.and.right", "The likely range", "Die wahrscheinliche Spanne",
                "Pulse and maximum are never exact. Next to the number you therefore see a range.",
                "Puls und Maximalpuls sind nie ganz genau. Darum siehst du neben der Zahl eine Spanne."),
        ],
        parts: [
            ScorePart("cardio", both("Heart", "Herz"), weight: nil,
                      both("Points from every minute with a raised pulse and movement, in a workout or not.",
                           "Punkte aus jeder Minute mit erhöhtem Puls und Bewegung, im Training und im Alltag.")),
            ScorePart("muscular", both("Muscles", "Muskeln"), weight: nil,
                      both("Points from your hard sets in George. Without sets Hera estimates from length and effort.",
                           "Punkte aus deinen harten Sätzen in George. Ohne Sätze schätzt Hera aus Dauer und Anstrengung.", .george,
                           alone: ("Points for strength training, estimated from length and effort.",
                                   "Punkte für Krafttraining, geschätzt aus Dauer und Anstrengung."))),
        ],
        notIncluded: [
            tip("cup.and.saucer", "A racing pulse at the desk", "Herzklopfen am Schreibtisch",
                "Coffee, heat or a tense meeting belong to Stress. No minute counts in both.",
                "Kaffee, Hitze oder eine angespannte Besprechung gehören zum Stress. Keine Minute zählt in beiden."),
            tip("scalemass", "The kilos you lift", "Die Kilos, die du hebst",
                "100 kg are light for one person and heavy for another. That's why effort counts and not weight.",
                "100 kg sind für die eine leicht und für den anderen schwer. Darum zählt die Anstrengung und nicht das Gewicht."),
            tip("heart.fill", "Your Recovery", "Deine Erholung",
                "It changes the target for the day, not the Strain itself.",
                "Sie ändert das Ziel für den Tag, nicht die Belastung selbst."),
        ],
        example: both("30 minutes of brisk walking give about 12%, an easy 45-minute run about 48%, an hour of hard running about 64%, an hour in the gym about 63%.",
                      "30 Minuten zügiges Gehen ergeben ungefähr 12 %, 45 Minuten lockeres Laufen 48 %, eine Stunde hartes Laufen 64 %, eine Stunde Krafttraining 63 %."),
        version: "strain.v1")

    // MARK: Recovery

    static let recovery = ScoreGuide(
        .recovery,
        question: both("How does last night compare with your own normal?", "Wie war die letzte Nacht, verglichen mit deinen üblichen Nächten?"),
        steps: [
            tip("ruler", "Learn your normal", "Dein Normal kennenlernen",
                "For each signal Hera takes the middle of your last 60 days and how much it usually varies.",
                "Für jedes Signal nimmt Hera die Mitte deiner letzten 60 Tage und wie stark es üblicherweise schwankt."),
            tip("moon.fill", "Compare the night", "Die Nacht vergleichen",
                "How far is last night from your normal, measured in your own usual swings? The night counts 60%, your last 7 days 40%.",
                "Wie weit ist die letzte Nacht von deinem Normal weg, gemessen an deinen eigenen Schwankungen? Die Nacht zählt 60 %, deine letzten 7 Tage 40 %."),
            tip("scalemass", "Weigh the signals", "Die Signale gewichten",
                "HRV, heart rate asleep, Sleep score and your check-in are put together. If one is missing, the others count more.",
                "HRV, Puls im Schlaf, Schlafwert und deine Angaben am Morgen kommen zusammen. Fehlt etwas, zählt der Rest mehr."),
            tip("exclamationmark.shield", "Look for something unusual", "Nach Auffälligem schauen",
                "If breathing rate, wrist temperature or blood oxygen clearly stand out, points go off. They never add any.",
                "Fallen Atemfrequenz, Handgelenktemperatur oder Blutsauerstoff deutlich auf, gehen Punkte weg. Dazu kommen durch sie nie welche."),
            tip("percent", "Turn it into percent", "In Prozent übersetzen",
                "An exactly normal night is 60%. From noon the number stays as it is.",
                "Eine genau normale Nacht ergibt 60 %. Ab Mittag bleibt die Zahl, wie sie ist."),
        ],
        parts: [
            ScorePart("hrv", both("HRV asleep", "HRV im Schlaf"), weight: 35,
                      both("Higher than usual adds points, up to a limit. Extremely high isn't better.",
                           "Höher als üblich bringt Punkte, aber nur bis zu einer Grenze. Extrem hoch ist nicht besser.")),
            ScorePart("sleepingHeartRate", both("Heart rate asleep", "Puls im Schlaf"), weight: 25,
                      both("Lower than usual adds points, higher takes some off.", "Niedriger als üblich bringt Punkte, höher kostet welche.")),
            ScorePart("sleep", both("Sleep score", "Schlafwert"), weight: 25,
                      both("Compared with your usual good nights. Too little sleep never becomes your normal, even when it happens often.",
                           "Im Vergleich mit deinen üblichen guten Nächten. Zu wenig Schlaf wird nie zu deinem Normal, auch wenn er oft vorkommt.")),
            ScorePart("checkIn", both("Your check-in", "Deine Angaben am Morgen"), weight: 15,
                      both("Energy, body and mood from 1 to 5. Without it the other three count more.",
                           "Energie, Körper und Stimmung von 1 bis 5. Ohne sie zählen die anderen drei mehr.")),
        ],
        notIncluded: [
            tip("flame", "Yesterday's Strain", "Die Belastung von gestern",
                "It already shows in your pulse and HRV. Counting it again would take points off twice for the same training.",
                "Sie zeigt sich schon in Puls und HRV. Noch einmal gezählt, würde dasselbe Training zweimal Punkte kosten."),
            tip("banknote", "Your sleep debt", "Dein Schlafrückstand",
                "It belongs to Energy. Recovery only looks at how the night went.",
                "Er gehört zur Energie. Die Erholung schaut nur, wie die Nacht war."),
            tip("leaf", "Meditation", "Meditation",
                "Studies found no reliable effect on resting HRV, so it gives no bonus.",
                "Studien fanden keine verlässliche Wirkung auf die HRV in Ruhe, darum gibt es keinen Bonus."),
        ],
        example: both("Everything as usual gives 60%. A slightly calmer pulse, a higher HRV and a good night give about 70%. A clearly higher pulse, a lower HRV and a short night together can end below 20%.",
                      "Alles wie üblich ergibt 60 %. Etwas ruhigerer Puls, höhere HRV und eine gute Nacht ergeben ungefähr 70 %. Deutlich höherer Puls, niedrigere HRV und eine kurze Nacht zusammen können unter 20 % enden."),
        version: "recovery.v1")

    // MARK: Sleep

    static let sleep = ScoreGuide(
        .sleepScore,
        question: both("How good was this one night?", "Wie gut war diese eine Nacht?"),
        steps: [
            tip("bed.double", "Find your night", "Deine Nacht finden",
                "Hera joins the sleep pieces from Apple Health to one night. It belongs to the day you wake up. When several devices recorded the same sleep, only one of them counts.",
                "Hera fügt die Schlafstücke aus Apple Health zu einer Nacht zusammen. Sie gehört zu dem Tag, an dem du aufwachst. Haben mehrere Geräte denselben Schlaf aufgezeichnet, zählt nur eines."),
            tip("target", "Take your sleep need", "Deinen Schlafbedarf nehmen",
                "Your goal or your sleep on free nights, a little more after active days and with sleep debt, less after naps.",
                "Dein Ziel oder dein Schlaf in freien Nächten, etwas mehr nach aktiven Tagen und bei Schlafrückstand, weniger nach Nickerchen."),
            tip("list.number", "Rate five parts", "Fünf Teile bewerten",
                "Each part gets 0 to 100 points for itself.",
                "Jeder Teil bekommt für sich 0 bis 100 Punkte."),
            tip("sum", "Put them together", "Zusammenzählen",
                "The parts are weighed as listed below. If one can't be measured, the others share its weight.",
                "Die Teile zählen so viel, wie unten steht. Lässt sich einer nicht messen, teilen sich die anderen sein Gewicht."),
        ],
        parts: [
            ScorePart("duration", both("Duration", "Dauer"), weight: 40,
                      both("Full points from your sleep need up to two hours more. Every tenth that is missing costs 20 points of this part.",
                           "Volle Punkte ab deinem Schlafbedarf bis zwei Stunden darüber. Jedes fehlende Zehntel kostet 20 Punkte dieses Teils.")),
            ScorePart("continuity", both("Sleeping through", "Durchschlafen"), weight: 20,
                      both("Efficiency from 85%, up to 20 minutes awake and at most one longer awakening are very good. If nobody recorded your awakenings, only the efficiency counts. If only the sleep itself is known, this part is left out.",
                           "Effizienz ab 85 %, bis 20 Minuten wach und höchstens einmal länger aufgewacht sind sehr gut. Hat niemand dein Aufwachen aufgezeichnet, zählt nur die Effizienz. Ist nur der Schlaf selbst bekannt, bleibt dieser Teil draußen.")),
            ScorePart("timing", both("Timing", "Zeitpunkt"), weight: 10,
                      both("The middle of the night and your wake-up time against your usual ones, and your bedtime against the plan. The middle half an hour off gives 88, an hour 61. Waking up has 15 minutes for free. Earlier to bed costs nothing when you wake up as usual.",
                           "Die Mitte der Nacht und deine Aufwachzeit im Vergleich zu sonst, dazu deine Bettzeit im Vergleich zum Plan. Liegt die Mitte eine halbe Stunde daneben, gibt das 88, eine Stunde 61. Beim Aufwachen sind 15 Minuten frei. Früher ins Bett kostet nichts, wenn du wie sonst aufwachst.")),
            ScorePart("depth", both("Deep and REM sleep", "Tief- und REM-Schlaf"), weight: 25,
                      both("Whether their shares are in the healthy range, deep sleep 60% and REM sleep 40%. Below the range the points fall quickly: at three quarters of it 56 are left, at half 25. A watch only estimates both, so the trend says more than one night.",
                           "Ob ihre Anteile im gesunden Bereich liegen, Tiefschlaf zu 60 %, REM-Schlaf zu 40 %. Darunter fallen die Punkte schnell: Bei drei Vierteln der Untergrenze bleiben 56, bei der Hälfte 25. Eine Uhr schätzt beide nur, darum sagt der Verlauf mehr als eine Nacht.")),
            ScorePart("latency", both("Falling asleep", "Einschlafen"), weight: 5,
                      both("5 to 20 minutes are ideal. With Apple Watch alone this is often unknown and then left out.",
                           "5 bis 20 Minuten sind ideal. Mit der Apple Watch allein ist das oft unbekannt und bleibt dann draußen.")),
        ],
        notIncluded: [
            tip("heart", "Heart rate and HRV", "Puls und HRV",
                "They say how your body recovered, so they belong to Recovery.",
                "Sie sagen, wie sich dein Körper erholt hat, also gehören sie zur Erholung."),
            tip("calendar.badge.clock", "Sleep regularity", "Schlafrhythmus",
                "It describes two weeks and not one night. You find it as a chart of its own.",
                "Er beschreibt zwei Wochen und nicht eine Nacht. Du findest ihn in einem eigenen Diagramm."),
            tip("banknote", "Older sleep debt", "Älterer Schlafrückstand",
                "It raises tonight's need a little but takes no points off a good night.",
                "Er hebt den Bedarf ein wenig, zieht einer guten Nacht aber keine Punkte ab."),
        ],
        example: both("7 h 30 min of sleep with a need of 8 h, 15 minutes awake and everything else as it should be give about 95%.",
                      "7 h 30 min Schlaf bei 8 h Bedarf, 15 Minuten wach und alles andere in Ordnung ergeben ungefähr 95 %."),
        version: "sleep.serena.v4")

    // MARK: Stress

    static let stress = ScoreGuide(
        .stress,
        question: both("How activated was your body while you weren't moving?", "Wie aktiviert war dein Körper, während du dich nicht bewegt hast?"),
        steps: [
            tip("ruler", "Your calm state", "Dein ruhiger Zustand",
                "From up to 60 days Hera learns your pulse and HRV while you are awake and still.",
                "Aus bis zu 60 Tagen lernt Hera deinen Puls und deine HRV, wenn du wach und ruhig bist."),
            tip("square.grid.3x1.below.line.grid.1x2", "Pieces of 15 minutes", "Stücke von 15 Minuten",
                "The day is cut into quarters of an hour. Pieces with movement, workouts and the 15 minutes afterwards are taken out.",
                "Der Tag wird in Viertelstunden geteilt. Stücke mit Bewegung, Trainings und die 15 Minuten danach kommen weg."),
            tip("heart", "Compare each piece", "Jedes Stück vergleichen",
                "Pulse higher or HRV lower than in your calm state gives a higher value. Calm sitting is about 25.",
                "Höherer Puls oder niedrigere HRV als in deinem ruhigen Zustand ergibt einen höheren Wert. Ruhiges Sitzen liegt bei ungefähr 25."),
            tip("chart.xyaxis.line", "The day's value", "Der Tageswert",
                "It is the average of all pieces, awake and asleep. It needs at least 2 hours of each.",
                "Er ist der Durchschnitt aller Stücke, wach und im Schlaf. Dafür braucht es von beiden mindestens 2 Stunden."),
        ],
        parts: [
            ScorePart("heartRate", both("Heart rate", "Puls"), weight: 60,
                      both("In studies it tells the most about activation, and the watch measures it often.",
                           "In Studien sagt er am meisten über Aktivierung aus, und die Uhr misst ihn oft.")),
            ScorePart("hrv", both("HRV", "HRV"), weight: 40,
                      both("Where your watch measured it. Else the pulse counts alone.", "Wo deine Uhr sie gemessen hat. Sonst zählt der Puls allein.")),
        ],
        notIncluded: [
            tip("figure.run", "Movement", "Bewegung",
                "A raised pulse from walking or sport is Strain.",
                "Erhöhter Puls durch Gehen oder Sport ist Belastung."),
            tip("checklist", "Tasks and focused work", "Aufgaben und Kopfarbeit",
                "They only count if your body reacts, and then the pulse shows it.",
                "Sie zählen nur, wenn dein Körper reagiert, und dann zeigt es der Puls."),
            tip("face.smiling", "Your mood", "Deine Stimmung",
                "The number can't tell joy from worry. You can note both in the journal.",
                "Die Zahl kann Freude nicht von Sorgen unterscheiden. Beides kannst du im Journal festhalten."),
        ],
        example: both("A calm night with 6 and a working day with 34 give a day's value of about 25.",
                      "Eine ruhige Nacht mit 6 und ein Arbeitstag mit 34 ergeben einen Tageswert von ungefähr 25."),
        version: "stress.v1")

    // MARK: Energy

    static let energy = ScoreGuide(
        .energy,
        question: both("How much is left in your tank?", "Wie viel ist noch in deinem Tank?"),
        steps: [
            tip("arrow.forward", "Start with yesterday", "Bei gestern anfangen",
                "What was left in the evening goes into the night with you.",
                "Was am Abend übrig war, geht mit dir in die Nacht."),
            tip("moon.fill", "Sleep fills", "Schlaf füllt auf",
                "The first hours fill most. Missing sleep from the last nights lowers the highest level, and a restless night fills less.",
                "Die ersten Stunden füllen am meisten. Fehlender Schlaf der letzten Nächte senkt den höchsten Stand, und eine unruhige Nacht füllt weniger."),
            tip("sun.max", "Being awake empties", "Wachsein leert",
                "Every hour takes a little of what is left. After about 16 hours awake it goes faster.",
                "Jede Stunde nimmt ein wenig von dem, was noch da ist. Nach ungefähr 16 Stunden Wachsein geht es schneller."),
            tip("flame", "Effort costs extra", "Anstrengung kostet extra",
                "Strain, Stress above 25 and focused work take more. Calm rest halves the loss.",
                "Belastung, Stress über 25 und konzentrierte Arbeit nehmen mehr. Ruhiges Rasten halbiert den Verlust."),
        ],
        parts: [
            ScorePart("charge", both("Sleep", "Schlaf"), weight: nil,
                      both("Fills the tank. Each hour of sleep debt lowers the ceiling by 2.5 points.",
                           "Füllt den Tank. Jede Stunde Schlafrückstand senkt die Obergrenze um 2,5 Punkte.")),
            ScorePart("awake", both("Being awake", "Wach sein"), weight: nil,
                      both("The largest part of a normal day.", "Der größte Teil an einem gewöhnlichen Tag.")),
            ScorePart("strain", both("Strain", "Belastung"), weight: nil,
                      both("A Strain of 30% takes about a fifth of what is left, 75% almost half.",
                           "Eine Belastung von 30 % nimmt ungefähr ein Fünftel vom Rest, 75 % fast die Hälfte.")),
            ScorePart("stress", both("Stress", "Stress"), weight: nil,
                      both("Only the part above 25, so a calm day costs nothing extra.", "Nur der Teil über 25, darum kostet ein ruhiger Tag nichts extra.")),
            ScorePart("focus", both("Focus time", "Fokuszeit"), weight: nil,
                      both("About 2% per power hour from Theo, at most eight a day.", "Ungefähr 2 % pro Power-Hour aus Theo, höchstens acht am Tag."), app: .theo),
            ScorePart("mindful", both("Mindful minutes", "Achtsame Minuten"), weight: nil,
                      both("A small plus, at most 3 points a day.", "Ein kleines Plus, höchstens 3 Punkte am Tag.")),
        ],
        notIncluded: [
            tip("heart.fill", "Your Recovery", "Deine Erholung",
                "It uses the same night. Counting it here would count the night twice.",
                "Sie nutzt dieselbe Nacht. Hier würde die Nacht dann doppelt zählen."),
            tip("fork.knife", "Food and coffee", "Essen und Kaffee",
                "Both change how you feel, but nobody can say by how much for you.",
                "Beides ändert, wie du dich fühlst, aber niemand kann sagen, wie viel bei dir."),
        ],
        example: both("After 8 hours of good sleep you start the day at about 85 to 90%. After a normal working day with a walk about 30% are left.",
                      "Nach 8 Stunden gutem Schlaf beginnst du den Tag mit ungefähr 85 bis 90 %. Nach einem gewöhnlichen Arbeitstag mit einem Spaziergang bleiben ungefähr 30 %."),
        version: "energy.v1")

    // MARK: Nutrition

    static let nutrition = ScoreGuide(
        .nutrition,
        question: both("How good was your food today?", "Wie gut war dein Essen heute?"),
        steps: [
            tip("tray.and.arrow.down", "Collect your food", "Dein Essen sammeln",
                "From Nina or Apple Health, never both for the same day.",
                "Aus Nina oder Apple Health, für denselben Tag nie aus beiden.", .nina,
                alone: ("From the food app you use, through Apple Health.",
                        "Aus deiner Ernährungs-App, über Apple Health.")),
            tip("divide", "Make days comparable", "Tage vergleichbar machen",
                "Most parts are rated per 1,000 kcal or as a share of your energy. So a big eater isn't better or worse off.",
                "Die meisten Teile zählen pro 1.000 kcal oder als Anteil deiner Energie. So hat niemand Vor- oder Nachteile, der viel isst."),
            tip("list.number", "Rate up to 13 parts", "Bis zu 13 Teile bewerten",
                "What your log doesn't know is left out, and the rest counts more.",
                "Was dein Tagebuch nicht weiß, bleibt draußen, und der Rest zählt mehr."),
            tip("wineglass", "Take alcohol off", "Alkohol abziehen",
                "0.3 points per gram, at most 15 points.",
                "0,3 Punkte pro Gramm, höchstens 15 Punkte."),
            tip("checkmark.circle", "Close the day", "Den Tag abschließen",
                "During the day the score is provisional, without calories and protein. It is final when the day is over and enough was logged.",
                "Untertags ist der Wert vorläufig, ohne Kalorien und Eiweiß. Endgültig ist er, wenn der Tag vorbei ist und genug eingetragen wurde."),
        ],
        parts: [
            ScorePart("protein", both("Protein", "Eiweiß"), weight: 14,
                      both("1.2 g per kilo of body weight, 1.6 g with regular strength training.", "1,2 g pro Kilo Körpergewicht, 1,6 g mit regelmäßigem Krafttraining.")),
            ScorePart("fibre", both("Fibre", "Ballaststoffe"), weight: 14,
                      both("At least 25 g a day.", "Mindestens 25 g am Tag.")),
            ScorePart("energy", both("Calories", "Kalorien"), weight: 12,
                      both("How close you are to your goal, in both directions.", "Wie nah du an deinem Ziel bist, in beide Richtungen.")),
            ScorePart("sugar", both("Sugar", "Zucker"), weight: 10,
                      both("Added sugar below 10% of your energy, better below 5%. Only 5 points if just total sugar is known.",
                           "Zugesetzter Zucker unter 10 % deiner Energie, besser unter 5 %. Nur 5 Punkte, wenn bloß der gesamte Zucker bekannt ist.")),
            ScorePart("saturatedFat", both("Saturated fat", "Gesättigte Fette"), weight: 8,
                      both("At most 10% of your energy, ideal up to 8%.", "Höchstens 10 % deiner Energie, ideal bis 8 %.")),
            ScorePart("sodium", both("Salt", "Salz"), weight: 8,
                      both("Measured as sodium, with some more room on training days.", "Gemessen als Natrium, mit etwas mehr Spielraum an Trainingstagen.")),
            ScorePart("vegetables", both("Vegetables", "Gemüse"), weight: 7,
                      both("240 g a day are ideal.", "Ideal sind 240 g am Tag."), app: .nina),
            ScorePart("fruit", both("Fruit", "Obst"), weight: 5, both("160 g a day are ideal.", "Ideal sind 160 g am Tag."), app: .nina),
            ScorePart("wholeGrains", both("Whole grains", "Vollkorn"), weight: 5,
                      both("75 to 90 g a day are ideal.", "Ideal sind 75 bis 90 g am Tag."), app: .nina),
            ScorePart("redMeat", both("Red and processed meat", "Rotes Fleisch und Wurst"), weight: 5,
                      both("The less, the more points.", "Je weniger, desto mehr Punkte."), app: .nina),
            ScorePart("fatQuality", both("Good fats", "Gute Fette"), weight: 4,
                      both("More unsaturated than saturated fat, ideal from 2.5 times on.", "Mehr ungesättigtes als gesättigtes Fett, ideal ab dem 2,5-Fachen."), app: .nina),
            ScorePart("nutsLegumes", both("Nuts and legumes", "Nüsse und Hülsenfrüchte"), weight: 4,
                      both("One portion a day is ideal.", "Ideal ist eine Portion am Tag."), app: .nina),
            ScorePart("diversity", both("Variety of plants", "Pflanzenvielfalt"), weight: 4,
                      both("30 different plants in a week are a good goal.", "30 verschiedene Pflanzen in einer Woche sind ein gutes Ziel."), app: .nina),
        ],
        notIncluded: [
            tip("waterbottle", "Water", "Wasser",
                "Your log rarely knows everything you drink, and thirst is a better guide.",
                "Dein Tagebuch kennt selten alles, was du trinkst, und der Durst ist ein besserer Ratgeber."),
            tip("cup.and.saucer", "Caffeine", "Koffein",
                "It says nothing about the quality of your food. It has its own curve for the evening.",
                "Es sagt nichts über die Qualität deines Essens. Für den Abend gibt es eine eigene Kurve."),
            tip("drop.halffull", "Glucose", "Glukose",
                "A sensor shows many things at once: food, sleep, stress and movement.",
                "Ein Sensor zeigt vieles auf einmal: Essen, Schlaf, Stress und Bewegung."),
        ],
        example: both("A usual mixed diet gives about 60. A day with porridge, lentils, plenty of vegetables, fruit and fish can reach 85 and more.",
                      "Gewöhnliche Mischkost ergibt ungefähr 60. Ein Tag mit Haferflocken, Linsen, viel Gemüse, Obst und Fisch kann 85 und mehr erreichen."),
        version: "nutrition.v1")

    // MARK: Biological Age

    static let biologicalAge = ScoreGuide(
        .biologicalAge,
        question: both("Which age do your values fit?", "Zu welchem Alter passen deine Werte?"),
        steps: [
            tip("birthday.cake", "Start at your real age", "Bei deinem echten Alter anfangen",
                "If everything is typical for your age and sex, you stay there: 0 years difference.",
                "Ist alles typisch für dein Alter und Geschlecht, bleibst du dort: 0 Jahre Unterschied."),
            tip("chart.xyaxis.line", "Look up each habit", "Jede Gewohnheit nachschlagen",
                "Large studies show how steps, sleep or fitness go along with risk. Hera turns this into years.",
                "Große Studien zeigen, wie Schritte, Schlaf oder Fitness mit dem Risiko zusammenhängen. Hera macht daraus Jahre."),
            tip("square.on.square", "Take out what overlaps", "Überschneidungen herausrechnen",
                "Fit people often walk more and have a lower pulse. So that nothing counts twice, related items count less.",
                "Fitte Menschen gehen oft mehr und haben einen ruhigeren Puls. Damit nichts doppelt zählt, zählen verwandte Punkte weniger."),
            tip("cross.case", "Add blood, if you have it", "Blut dazunehmen, wenn es da ist",
                "Nine blood values are compared with what is typical for your age. They count fully for 3 months and then less, until nothing is left after a year.",
                "Neun Blutwerte werden mit dem verglichen, was in deinem Alter typisch ist. Sie zählen 3 Monate voll und dann weniger, bis nach einem Jahr nichts mehr übrig ist."),
            tip("arrow.left.and.right", "Say how sure it is", "Sagen, wie sicher es ist",
                "You see a likely range and a confidence. Below 40% there is no number.",
                "Du siehst eine wahrscheinliche Spanne und eine Sicherheit. Unter 40 % gibt es keine Zahl."),
        ],
        parts: [
            ScorePart("sleep", both("Sleep", "Schlaf"), weight: nil,
                      both("Length and regularity of the last 28 days.", "Dauer und Regelmäßigkeit der letzten 28 Tage.")),
            ScorePart("activity", both("Activity", "Aktivität"), weight: nil,
                      both("Steps, minutes in the heart rate zones and strength training.", "Schritte, Minuten in den Pulszonen und Krafttraining.")),
            ScorePart("fitness", both("Fitness", "Fitness"), weight: nil,
                      both("VO₂max, resting heart rate while awake and one body measure: waist, else body fat, else BMI.",
                           "VO₂max, Ruhepuls im Wachsein und ein Körpermaß: Taille, sonst Körperfett, sonst BMI.")),
            ScorePart("lifestyle", both("Lifestyle", "Lebensstil"), weight: nil,
                      both("Food, smoking and alcohol. Alcohol never gives a bonus.", "Essen, Rauchen und Alkohol. Alkohol bringt nie einen Bonus.")),
            ScorePart("blood", both("Blood and blood pressure", "Blut und Blutdruck"), weight: nil,
                      both("Nine common values, cholesterol, long-term sugar and the upper blood pressure value.",
                           "Neun gängige Werte, Cholesterin, Langzeitzucker und der obere Blutdruckwert.")),
            ScorePart("background", both("Background", "Hintergrund"), weight: nil,
                      both("Your answers about family, illnesses and how life feels. All of them are optional.",
                           "Deine Antworten zu Familie, Krankheiten und Lebensgefühl. Alle sind freiwillig.")),
        ],
        notIncluded: [
            tip("waveform.path.ecg", "HRV", "HRV",
                "The watch measures it differently than the studies did, and the resting pulse already says part of it. You see it anyway.",
                "Die Uhr misst sie anders als die Studien, und der Ruhepuls sagt schon einen Teil davon. Du siehst sie trotzdem."),
            tip("sun.max", "Daylight and stress of a day", "Tageslicht und der Stress eines Tages",
                "There are no usable numbers yet on what they mean for years.",
                "Es gibt noch keine brauchbaren Zahlen dazu, was sie in Jahren bedeuten."),
            tip("calendar", "Good and bad days", "Gute und schlechte Tage",
                "Only averages over 28 days count. One party changes nothing.",
                "Es zählt nur der Schnitt von 28 Tagen. Ein Fest ändert nichts."),
        ],
        example: both("A person of 40 with 7,000 steps, average fitness and 7 hours of regular sleep stays near 40. With clearly better fitness, two strength sessions a week and good blood values it can be some years less.",
                      "Ein Mensch mit 40, 7.000 Schritten, durchschnittlicher Fitness und 7 Stunden regelmäßigem Schlaf bleibt nahe bei 40. Mit deutlich besserer Fitness, zweimal Krafttraining pro Woche und guten Blutwerten können es ein paar Jahre weniger sein."),
        version: "bioage.v1")
}
