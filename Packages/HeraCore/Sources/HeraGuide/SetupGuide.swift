import HeraBase

/// One app or device on the page "How to get the most out of Hera".
public struct SetupSection: Hashable, Sendable, Identifiable {
    public var id: String
    public var symbol: String
    public var title: LocalText
    /// What Hera can do with it.
    public var gain: LocalText
    public var steps: [GuideTip]

    public init(_ id: String, symbol: String, title: LocalText, gain: LocalText, steps: [GuideTip]) {
        self.id = id
        self.symbol = symbol
        self.title = title
        self.gain = gain
        self.steps = steps
    }
}

/// The page "How to get the most out of Hera". Names of switches are the ones in the apps, in the language they have there.
public enum SetupGuide {
    public static var title: String { tr("How to get the most out of Hera", "So holst du das meiste aus Hera heraus") }

    public static var intro: String {
        tr("You don't need all of this. Start with your watch at night, everything else makes Hera better step by step.",
           "Du brauchst nicht alles davon. Fang mit der Uhr in der Nacht an, der Rest macht Hera Schritt für Schritt besser.")
    }

    /// Holds for every sibling app: they talk through a shared folder that only exists on one device.
    public static var appsNote: String {
        tr("Hera only sees apps that are on this device. Open each of them once after switching it on, then today's data arrive.",
           "Hera sieht nur Apps auf diesem Gerät. Öffne jede nach dem Einschalten einmal, dann kommen die Daten von heute an.")
    }

    public static let devices: [SetupSection] = [
        SetupSection("watch", symbol: "applewatch", title: both("Apple Watch", "Apple Watch"),
                     gain: both("The most important source: pulse, sleep, HRV and workouts.", "Die wichtigste Quelle: Puls, Schlaf, HRV und Trainings."), steps: [
            tip("moon.fill", "Wear it at night", "Trag sie in der Nacht",
                "Without a night there is no Recovery. Charge it while you shower or before bed.",
                "Ohne Nacht gibt es keine Erholung. Lade sie, während du duschst oder bevor du ins Bett gehst."),
            tip("bed.double", "Switch on sleep tracking", "Schalte die Schlafaufzeichnung ein",
                "In the Watch app under Sleep: Track Sleep with Apple Watch. Set a sleep schedule as well.",
                "In der Watch-App unter „Schlaf“: Schlaf mit der Apple Watch aufzeichnen. Leg auch einen Schlafplan an."),
            tip("moon.zzz", "Use the Sleep Focus", "Nutz den Fokus Schlafen",
                "Only with it does the watch measure your wrist temperature. The schedule switches it on by itself.",
                "Nur damit misst die Uhr deine Handgelenktemperatur. Mit dem Schlafplan geht er von selbst an."),
            tip("hand.raised", "Check wrist detection", "Prüf die Handgelenkerkennung",
                "In the Watch app under Passcode. Without it many background measurements are missing.",
                "In der Watch-App unter „Code“. Ohne sie fehlen viele Messungen im Hintergrund."),
            tip("figure.run", "Start your workouts", "Starte deine Trainings",
                "In a workout the watch measures much more often. Afterwards, rate how hard it was.",
                "Im Training misst die Uhr viel öfter. Gib danach an, wie anstrengend es war."),
            tip("location", "Go outdoors with GPS", "Geh mit GPS ins Freie",
                "Outdoor walks, runs and hikes of 20 minutes give you a VO₂max.",
                "Gehen, Laufen oder Wandern im Freien, 20 Minuten lang, gibt dir eine VO₂max."),
        ]),
        SetupSection("iphone", symbol: "iphone", title: both("iPhone", "iPhone"),
                     gain: both("The home of Apple Health, where everything comes together.", "Das Zuhause von Apple Health, wo alles zusammenkommt."), steps: [
            tip("person.crop.circle", "Fill in your health details", "Füll deine Gesundheitsdetails aus",
                "Birth date, sex, height and weight in the Health app. Your watch calculates with them too.",
                "Geburtsdatum, Geschlecht, Größe und Gewicht in der Health-App. Auch deine Uhr rechnet damit."),
            tip("heart.text.square", "Let Hera read everything", "Lass Hera alles lesen",
                "Settings → Privacy & Security → Health → Hera. Choose all recorded data, so Hera knows your past.",
                "Einstellungen → Datenschutz & Sicherheit → Health → Hera. Nimm alle aufgezeichneten Daten, dann kennt Hera deine Vergangenheit."),
            tip("arrow.clockwise", "Allow background refresh", "Erlaub die Hintergrundaktualisierung",
                "Settings → General → Background App Refresh. Then your numbers are ready in the morning.",
                "Einstellungen → Allgemein → Hintergrundaktualisierung. Dann sind deine Zahlen in der Früh fertig."),
            tip("square.and.pencil", "Answer the morning check-in", "Beantworte die Fragen am Morgen",
                "Three taps for energy, body and mood. Your feeling counts 15% in Recovery.",
                "Dreimal tippen für Energie, Körper und Stimmung. Dein Gefühl zählt 15 % in der Erholung."),
        ]),
    ]

    /// The switch keeps its German name in Nina and Theo; Maria translates it.
    private static func deliver(_ english: String, _ german: String, name: String = "“An Thalia liefern”") -> GuideTip {
        tip("arrow.up.forward.app", "Switch on \(name)", "Schalte „An Thalia liefern“ ein", english, german)
    }

    /// Only the apps this person has.
    public static var apps: [SetupSection] { allApps.filter { SiblingApp(rawValue: $0.id).map(SiblingApps.knows) ?? true } }

    public static let allApps: [SetupSection] = [
        SetupSection("george", symbol: "dumbbell.fill", title: both("George", "George"),
                     gain: both("Your sets and muscles, for Strain, muscular load and muscle freshness.",
                                "Deine Sätze und Muskeln, für Belastung, Muskelbelastung und Muskelfrische."), steps: [
            tip("heart.fill", "Save workouts to Apple Health", "Sichere Trainings in Apple Health",
                "The switch is in George's settings. Then pulse and sets come together in one workout.",
                "In George heißt der Schalter „Save workouts to Apple Health“. So kommen Puls und Sätze in einem Training zusammen."),
            tip("arrow.up.forward.app", "Switch on “Send to Thalia”", "Schalte „Send to Thalia“ ein",
                "In George under Settings → Thalia. Hera uses the same folder.",
                "In George unter „Settings“ → „Thalia“. Hera nutzt denselben Ordner."),
            tip("square.and.pencil", "Log repetitions in reserve", "Trag Wiederholungen in Reserve ein",
                "It is the most important detail for your muscle points.",
                "Das ist die wichtigste Angabe für deine Muskelpunkte."),
        ]),
        SetupSection("serena", symbol: "moon.zzz.fill", title: both("Serena", "Serena"),
                     gain: both("The same sleep score, need and debt in both apps, how you slept in your own words, and nights without a watch.",
                                "Derselbe Schlafwert, Bedarf und Rückstand in beiden Apps, wie du selbst geschlafen hast, und Nächte ohne Uhr."), steps: [
            tip("moon.zzz", "Leave “An Hera liefern” on", "Lass „An Hera liefern“ an",
                "In Serena under Einstellungen → Hera. She then leaves a small file for Hera on this device. Switched off, Hera calculates your nights herself.",
                "In Serena unter Einstellungen → Hera. Sie legt dann eine kleine Datei für Hera auf dieses Gerät. Ist es aus, berechnet Hera deine Nächte selbst."),
            tip("arrow.up.forward.app", "Open it once on this device", "Öffne sie einmal auf diesem Gerät",
                "Your sleep diary and the evening routine then reach Hera by themselves.",
                "Dann kommen Schlaftagebuch und Abendroutine von selbst zu Hera."),
            tip("book", "Fill in the diary without a watch", "Führ das Tagebuch, wenn die Uhr fehlt",
                "Then your sleep bank has no gaps.", "Dann hat dein Schlafkonto keine Lücken."),
        ]),
        SetupSection("nina", symbol: "fork.knife", title: both("Nina", "Nina"),
                     gain: both("Meals, water and weight, for the nutrition score and energy balance.",
                                "Mahlzeiten, Wasser und Gewicht, für Ernährungswert und Energiebilanz."), steps: [
            tip("heart.fill", "Share with Apple Health", "Mit Apple Health teilen",
                "In Nina under Settings → Apple Health. Fibre, sugar, salt and caffeine only arrive this way.",
                "In Nina unter Einstellungen → Apple Health. Ballaststoffe, Zucker, Salz und Koffein kommen nur so an."),
            deliver("In Nina under Settings → Thalia. Calories, protein and water then also come directly.",
                    "In Nina unter Einstellungen → Thalia. Dann kommen Kalorien, Eiweiß und Wasser auch direkt."),
            tip("list.bullet.clipboard", "Log whole days", "Trag ganze Tage ein",
                "Three complete days a week are better than seven halves.",
                "Drei vollständige Tage pro Woche sind besser als sieben halbe."),
        ]),
        SetupSection("maria", symbol: "leaf.fill", title: both("Maria", "Maria"),
                     gain: both("Meditation, breathing and breaks, with their effect on your curve.",
                                "Meditation, Atmung und Pausen, mit ihrer Wirkung auf deine Kurve."), steps: [
            tip("heart.fill", "Allow mindful minutes", "Erlaub achtsame Minuten",
                "Let Maria write to Apple Health. Hera then knows when each session began and ended.",
                "Lass Maria in Apple Health schreiben. Dann weiß Hera, wann jede Einheit begonnen und geendet hat."),
            deliver("In Maria's settings. It is on from the start.", "In den Einstellungen von Maria. Es ist von Anfang an eingeschaltet.",
                    name: "“Deliver to Thalia”"),
        ]),
        SetupSection("theo", symbol: "checklist", title: both("Theo", "Theo"),
                     gain: both("Finished tasks and focused hours, for Energy and your patterns.",
                                "Erledigte Aufgaben und konzentrierte Stunden, für Energie und deine Muster."), steps: [
            deliver("In Theo's settings under Thalia.", "In den Einstellungen von Theo unter Thalia."),
            tip("timer", "Track power hours", "Erfass Power-Hours",
                "Only focused time takes from your Energy. A long list alone does not.",
                "Nur konzentrierte Zeit nimmt von deiner Energie. Eine lange Liste allein tut das nicht."),
        ]),
        SetupSection("finn", symbol: "eurosign.circle.fill", title: both("Finn", "Finn"),
                     gain: both("Spending by category, only for patterns in the journal.", "Ausgaben je Kategorie, nur für Muster im Journal."), steps: [
            tip("arrow.up.forward.app", "Leave “All spending per day” on", "Lass „Alle Ausgaben je Tag“ ein",
                "In Finn under Settings → Thalia. Or switch it off and choose single categories, for example restaurants.",
                "In Finn unter Einstellungen → Thalia. Oder schalte es aus und wähl einzelne Kategorien, zum Beispiel Restaurants."),
            tip("person.crop.circle", "Choose who you are", "Wähl aus, wer du bist",
                "Only bookings where you are the person count, in households you created yourself and that use euros.",
                "Es zählen nur Buchungen, bei denen du die Person bist, und nur in Haushalten, die du selbst angelegt hast und die in Euro rechnen."),
        ]),
        SetupSection("thalia", symbol: "flag.checkered", title: both("Thalia", "Thalia"),
                     gain: both("Your big goals, so Hera knows what matters to you.", "Deine großen Ziele, damit Hera weiß, was dir wichtig ist."), steps: [
            tip("square.grid.2x2", "Open it once on this device", "Öffne sie einmal auf diesem Gerät",
                "Then its list of goals is in the shared folder and Hera can show them.",
                "Dann liegt ihre Liste der Ziele im gemeinsamen Ordner, und Hera kann sie zeigen."),
        ]),
    ]

    /// Devices first, because they bring the most.
    public static var sections: [SetupSection] { devices + apps }
}
