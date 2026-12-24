import HeraBase

/// One group of Apple Health types on the page before the permission sheet: what Hera reads and why.
public struct HealthReadingGroup: Hashable, Sendable, Identifiable {
    public var id: String
    public var symbol: String
    public var title: LocalText
    /// The single types, in plain words.
    public var items: [LocalText]
    public var why: LocalText
    /// What is missing in Hera if this stays switched off.
    public var without: LocalText

    public init(_ id: String, symbol: String, title: LocalText, items: [LocalText], why: LocalText, without: LocalText) {
        self.id = id
        self.symbol = symbol
        self.title = title
        self.items = items
        self.why = why
        self.without = without
    }
}

/// The page "What Hera reads and why". Follows the list of types the app asks for.
public enum HealthReading {
    public static var title: String { tr("What Hera reads and why", "Was Hera liest und warum") }

    public static var intro: String {
        tr("Hera lives from your data in Apple Health. You decide what Hera may read, type by type, and you can change it at any time.",
           "Hera lebt von deinen Daten in Apple Health. Du entscheidest für jede Art einzeln, was Hera lesen darf, und kannst es jederzeit ändern.")
    }

    /// Shown right above the button that opens Apple's sheet.
    public static var beforeAsking: String {
        tr("The easiest way is Turn On All in the next step. If iOS asks for how long, choose all recorded data. With only 30 days Hera needs weeks to get to know you.",
           "Am einfachsten geht es im nächsten Schritt mit „Alle aktivieren“. Fragt iOS nach dem Zeitraum, nimm alle aufgezeichneten Daten. Mit nur 30 Tagen braucht Hera Wochen, um dich kennenzulernen.")
    }

    public static var changeLater: String {
        tr("To change it later: Settings → Privacy & Security → Health → Hera.",
           "Später ändern: Einstellungen → Datenschutz & Sicherheit → Health → Hera.")
    }

    /// Apple hides denied access on purpose, so Hera can only say "no data".
    public static var deniedLooksEmpty: String {
        tr("Apple doesn't tell apps what you switched off. For Hera it then looks as if there were no data. If a number is missing, look there first.",
           "Apple verrät Apps nicht, was du ausgeschaltet hast. Für Hera sieht das dann aus, als gäbe es keine Daten. Fehlt eine Zahl, schau zuerst dort nach.")
    }

    public static let sources: [GuideSource] = [.appleHealthAccess, .appleHealthPrivacy]

    private static func names(_ pairs: (String, String)...) -> [LocalText] { pairs.map { both($0.0, $0.1) } }

    public static let groups: [HealthReadingGroup] = [
        HealthReadingGroup("heart", symbol: "heart.fill", title: both("Heart", "Herz"),
                           items: names(("Heart rate", "Puls"), ("Resting heart rate", "Ruhepuls"),
                                        ("Walking heart rate", "Puls beim Gehen"), ("Heart rate recovery", "Puls-Erholung"),
                                        ("Heart rate variability", "Herzratenvariabilität"), ("Single heartbeats", "Einzelne Herzschläge"),
                                        ("Cardio fitness (VO₂max)", "Cardiofitness (VO₂max)")),
                           why: both("The most important group. Strain, Recovery, Stress, Energy and your heart rate zones are built on it.",
                                     "Die wichtigste Gruppe. Belastung, Erholung, Stress, Energie und deine Pulszonen bauen darauf auf."),
                           without: both("No Recovery and no Stress, and Strain is only a rough estimate.",
                                         "Keine Erholung und kein Stress, und die Belastung ist nur grob geschätzt.")),
        HealthReadingGroup("sleep", symbol: "bed.double.fill", title: both("Sleep", "Schlaf"),
                           items: names(("Sleep with its stages", "Schlaf mit seinen Phasen"), ("Time in bed", "Zeit im Bett")),
                           why: both("For your Sleep score, sleep need, sleep bank and rhythm. It also tells Hera which pulse belongs to the night.",
                                     "Für Schlafwert, Schlafbedarf, Schlafkonto und Rhythmus. So weiß Hera auch, welcher Puls zur Nacht gehört."),
                           without: both("No Sleep score. Recovery has no night to look at.", "Kein Schlafwert. Der Erholung fehlt dann die Nacht.")),
        HealthReadingGroup("night", symbol: "moon.stars.fill", title: both("Signals at night", "Signale in der Nacht"),
                           items: names(("Breathing rate", "Atemfrequenz"), ("Blood oxygen", "Blutsauerstoff"),
                                        ("Wrist temperature", "Handgelenktemperatur"), ("Breathing disturbances", "Atemstörungen"),
                                        ("Sound level around you", "Lautstärke der Umgebung")),
                           why: both("To notice when your body is different than usual. The sound level only shows how loud your night was.",
                                     "Damit auffällt, wenn dein Körper anders ist als sonst. Die Lautstärke zeigt nur, wie laut deine Nacht war."),
                           without: both("Recovery still works but notices less.", "Die Erholung gibt es trotzdem, sie bemerkt aber weniger.")),
        HealthReadingGroup("movement", symbol: "figure.walk", title: both("Movement", "Bewegung"),
                           items: names(("Steps", "Schritte"), ("Exercise minutes", "Trainingsminuten"), ("Stand hours", "Stehstunden"),
                                        ("Active and resting energy", "Aktive Energie und Ruheenergie"), ("Flights climbed", "Stockwerke"),
                                        ("Walking, running, cycling and swimming distance", "Strecken beim Gehen, Laufen, Radfahren und Schwimmen"),
                                        ("Physical effort", "Körperliche Anstrengung"), ("Walking steadiness", "Gangstabilität"),
                                        ("Walking speed", "Gehtempo"), ("Six-minute walk", "Sechs-Minuten-Gehtest")),
                           why: both("Shows your activity and tells effort apart from stress: a fast pulse with steps is Strain, without them it is Stress.",
                                     "Zeigt deine Aktivität und trennt Anstrengung von Stress: Schneller Puls mit Schritten ist Belastung, ohne Schritte ist er Stress."),
                           without: both("No activity charts, and Hera can hardly separate Strain and Stress.",
                                         "Keine Aktivität in den Diagrammen, und Hera kann Belastung und Stress kaum trennen.")),
        HealthReadingGroup("workouts", symbol: "figure.run", title: both("Workouts", "Trainings"),
                           items: names(("Workouts", "Trainings"), ("Your effort rating", "Deine Angabe zur Anstrengung"),
                                        ("Apple's estimated effort", "Apples geschätzte Anstrengung")),
                           why: both("Shows what you trained, how long and how hard. Hera doesn't read your routes.",
                                     "Zeigt, was du trainiert hast, wie lange und wie hart. Deine Strecken auf der Karte liest Hera nicht."),
                           without: both("Training load and today's target are missing.", "Trainingsbelastung und Ziel für heute fehlen.")),
        HealthReadingGroup("food", symbol: "fork.knife", title: both("Food and drinks", "Essen und Trinken"),
                           items: names(("Calories, protein, carbs and fat", "Kalorien, Eiweiß, Kohlenhydrate und Fett"),
                                        ("Saturated fat, fibre and sugar", "Gesättigte Fette, Ballaststoffe und Zucker"),
                                        ("Sodium and potassium", "Natrium und Kalium"), ("Water", "Wasser"), ("Caffeine", "Koffein"),
                                        ("Alcoholic drinks", "Alkoholische Getränke")),
                           why: both("For the nutrition score, the caffeine curve and patterns in your journal. It works with Nina and other food apps.",
                                     "Für den Ernährungswert, die Koffeinkurve und Muster im Journal. Das geht mit Nina und anderen Ernährungs-Apps.", .nina,
                                     alone: ("For the nutrition score, the caffeine curve and patterns in your journal. It works with every food app that writes to Apple Health.",
                                             "Für den Ernährungswert, die Koffeinkurve und Muster im Journal. Das geht mit jeder Ernährungs-App, die in Apple Health schreibt.")),
                           without: both("No nutrition score, unless Nina is on this device.", "Kein Ernährungswert, außer Nina ist auf diesem Gerät.", .nina,
                                         alone: ("No nutrition score.",
                                                 "Kein Ernährungswert."))),
        HealthReadingGroup("body", symbol: "figure.arms.open", title: both("Body", "Körper"),
                           items: names(("Weight and height", "Gewicht und Größe"), ("Body fat and lean mass", "Körperfett und fettfreie Masse"),
                                        ("Waist", "Taille"), ("Blood pressure", "Blutdruck"), ("Body temperature", "Körpertemperatur")),
                           why: both("For the charts, your protein goal and Biological Age.", "Für die Diagramme, dein Eiweißziel und das biologische Alter."),
                           without: both("You can type these values in yourself.", "Du kannst diese Werte auch selbst eintragen.")),
        HealthReadingGroup("glucose", symbol: "drop.halffull", title: both("Glucose", "Glukose"),
                           items: names(("Blood glucose", "Blutzucker")),
                           why: both("Only shown if you wear a glucose sensor or use a meter. It never changes a score.",
                                     "Nur sichtbar, wenn du einen Glukosesensor trägst oder selbst misst. Sie ändert nie einen Wert."),
                           without: both("If you don't measure it, you won't miss anything.", "Wenn du sie nicht misst, fehlt dir nichts.")),
        HealthReadingGroup("mind", symbol: "brain.head.profile", title: both("Mind and daylight", "Kopf und Tageslicht"),
                           items: names(("Mindful minutes", "Achtsame Minuten"), ("State of mind", "Gemütszustand"),
                                        ("Time in daylight", "Zeit bei Tageslicht")),
                           why: both("To show what goes along with calm days and good nights.", "Um zu zeigen, was mit ruhigen Tagen und guten Nächten einhergeht."),
                           without: both("Fewer patterns in the journal. Mood can also come from your morning check-in.",
                                         "Weniger Muster im Journal. Die Stimmung kann auch aus deinen Angaben am Morgen kommen.")),
        HealthReadingGroup("person", symbol: "person.crop.circle", title: both("About you", "Über dich"),
                           items: names(("Date of birth", "Geburtsdatum"), ("Biological sex", "Biologisches Geschlecht"),
                                        ("Wheelchair use", "Rollstuhlnutzung")),
                           why: both("For your maximum heart rate, comparisons with people of your age and the right activity type.",
                                     "Für deinen Maximalpuls, Vergleiche mit Menschen in deinem Alter und die passende Art der Aktivität."),
                           without: both("Hera asks you for them instead.", "Dann fragt Hera dich danach.")),
    ]

    public static let writes: [GuideTip] = [
        tip("brain.head.profile", "Mindful minutes", "Achtsame Minuten",
            "Only the ones you log or do in Hera itself.", "Nur die, die du in Hera selbst einträgst oder machst."),
        tip("face.smiling", "State of mind", "Gemütszustand",
            "Only when you enter your mood in Hera.", "Nur wenn du deine Stimmung in Hera einträgst."),
    ]

    public static var writesNothingElse: String {
        tr("Hera writes nothing else to Apple Health. Scores stay in Hera, because they are estimates and not measurements.",
           "Sonst schreibt Hera nichts in Apple Health. Die Werte bleiben in Hera, denn sie sind Schätzungen und keine Messungen.")
    }

    public static let notRead: [GuideTip] = [
        tip("waveform.path.ecg.rectangle", "ECGs and heart rhythm notices", "EKGs und Hinweise zum Herzrhythmus",
            "They belong to you and your doctor. Apple already tells you about them.",
            "Die gehören dir und deiner Ärztin oder deinem Arzt. Apple meldet sie dir schon selbst."),
        tip("map", "Maps of your workouts", "Karten deiner Trainings",
            "No score needs to know where you were.", "Kein Wert muss wissen, wo du warst."),
        tip("pills", "Medicines and health records", "Medikamente und Gesundheitsakten",
            "You enter lab reports in Hera yourself.", "Laborbefunde trägst du in Hera selbst ein."),
    ]
}
