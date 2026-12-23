import BinisoftKitCore
import Foundation
import HeraBase

/// What the practice page shows right now; the tour ticks its steps off with it.
public struct HeraTourSnapshot: Equatable {
    public var day = 0
    public var tab = "home"
    public var openMetrics = 0
    public var checkInAnswers = 0
    public var journalAnswers = 0
    public var isCreateOpen = false
    public var isImportOpen = false
    public var isBuddyOpen = false
    public var isSettingsOpen = false
    public var questionsAsked = 0
    public var runningPrograms = 0
    public var favourites: [String] = []

    public init() {}

    public var isOnJournal: Bool { tab == "journal" }
    public var isOnFitness: Bool { tab == "fitness" }
    public var isOnBiology: Bool { tab == "biology" }
}

/// Hera's tour. She leads through it herself, so she says "I"; only the app and its buttons are called Hera. New steps get `since` = the new
/// version, so people who know the tour only see what is new.
public enum HeraTour {
    public static let version = 3

    public static func catalog() -> TourCatalog<HeraTourSnapshot> {
        TourCatalog(
            version: version,
            welcome: TourStep(id: "welcome", symbol: "hand.wave", title: tr("Hello, I'm Hera", "Hallo, ich bin Hera"),
                              body: tr("Three minutes to try things out, with a made-up person. Your own data stays untouched. Whatever you have done ticks itself off.",
                                       "Drei Minuten zum Ausprobieren, mit einer erfundenen Person. Deine eigenen Daten bleiben unberührt. Was du gemacht hast, hakt sich von selbst ab.")),
            whatsNew: TourStep(id: "whats-new", symbol: "sparkles", title: tr("What's new in Hera", "Neu in Hera"),
                               body: tr("A few new things, right on the practice page.", "Ein paar neue Dinge, gleich auf der Übungsseite.")),
            finish: TourStep(id: "finish", symbol: "checkmark.seal.fill", title: tr("That's it", "Das war's"),
                             body: tr("Next, I ask for Apple Health and then read your past, newest days first. You can replay the tour in Settings.",
                                      "Als Nächstes frage ich nach Apple Health und lese dann deine Vergangenheit, die neuesten Tage zuerst. Die Tour findest du jederzeit in den Einstellungen."),
                             macBody: tr("On the Mac, I show what your iPhone sends. You can replay the tour in the Help menu.",
                                         "Am Mac zeige ich dir, was dein iPhone schickt. Die Tour findest du jederzeit im Menü Hilfe.")),
            steps: steps)
    }

    private static var steps: [TourStep<HeraTourSnapshot>] {
        [
            TourStep(id: "rings", symbol: "circle.circle", title: tr("Strain, Recovery, Sleep", "Belastung, Erholung, Schlaf"),
                     body: tr("The three rings are your day. Tap one to see why it is what it is.", "Die drei Ringe sind dein Tag. Tippe auf einen und sieh, wie er zustande kommt."),
                     macBody: tr("The three rings are your day. Click one to see why it is what it is.", "Die drei Ringe sind dein Tag. Klicke auf einen und sieh, wie er zustande kommt."),
                     goal: .increased(\.openMetrics)),
            TourStep(id: "how", symbol: "function", title: tr("Nothing is a secret", "Nichts ist geheim"),
                     body: tr("Every page ends with “How Hera calculates this”: the parts, their weight and how sure I am. Each number exists only once in the whole app. Go back when you're ready.",
                              "Auf jeder Seite steht unten „So rechnet Hera“: die Teile, ihr Gewicht und wie sicher ich bin. Jede Zahl gibt es in der ganzen App nur einmal. Geh zurück, wenn du so weit bist.")),
            TourStep(id: "day", symbol: "calendar", title: tr("Travel in time", "Durch die Zeit reisen"),
                     body: tr("Swipe across the rings to see yesterday, or tap the date for the calendar.", "Wische über die Ringe zu gestern oder tippe auf das Datum für den Kalender."),
                     macBody: tr("Use the arrows next to the date, or press ⌘← and ⌘→.", "Nimm die Pfeile neben dem Datum oder drücke ⌘← und ⌘→."),
                     goal: .changed(\.day)),
            TourStep(id: "journal", symbol: "book.fill", title: tr("Tell me about your day", "Erzähl mir von deinem Tag"),
                     body: tr("Open Journal and answer a question. After a few weeks I show you what goes along with your good days.",
                              "Öffne das Journal und beantworte eine Frage. Nach ein paar Wochen zeige ich dir, was mit deinen guten Tagen zusammenhängt."),
                     goal: .increased(\.journalAnswers)),
            TourStep(id: "create", symbol: "plus", title: tr("One button for everything new", "Ein Knopf für alles Neue"),
                     body: tr("Tap + to log, measure, start a session, make a goal or import a plan.", "Tippe auf +, um etwas einzutragen, zu messen, eine Einheit zu starten, ein Ziel anzulegen oder einen Plan zu importieren."),
                     macBody: tr("Click + or press ⌘N to log, measure, make a goal or import a plan.", "Klicke auf + oder drücke ⌘N, um etwas einzutragen, zu messen, ein Ziel anzulegen oder einen Plan zu importieren."),
                     goal: .isTrue(\.isCreateOpen)),
            TourStep(id: "import", symbol: "square.and.arrow.down", title: tr("Let another AI write your plan", "Lass eine andere KI deinen Plan schreiben"),
                     body: tr("Choose Import, copy the ready-made prompt into any AI and bring its file back. I build the whole program from it, with spoken instructions.",
                              "Wähle Importieren, kopiere den fertigen Prompt in eine KI deiner Wahl und hole ihre Datei zurück. Ich baue daraus das ganze Programm, auch mit gesprochener Anleitung."),
                     goal: .isTrue(\.isImportOpen)),
            TourStep(id: "programs", symbol: "flag.fill", title: tr("Start a program", "Starte ein Programm"),
                     body: tr("Under Fitness → Programs, pick one and start it. Its steps then appear on your Home page every day.",
                              "Wähle unter Fitness → Programme eines aus und starte es. Seine Schritte stehen dann jeden Tag auf deiner Startseite."),
                     goal: .increased(\.runningPrograms)),
            TourStep(id: "biology", symbol: "leaf.fill", title: tr("Your Biological Age", "Dein biologisches Alter"),
                     body: tr("Open Biology. Photos and PDFs of lab reports go in here too. I show you every value with its range and your history.",
                              "Öffne Biologie. Auch Fotos und PDFs von Laborbefunden kommen hier hinein. Ich zeige dir jeden Wert mit seinem Bereich und deinem Verlauf."),
                     goal: .isTrue(\.isOnBiology)),
            TourStep(id: "buddy", symbol: "bubble.left.and.text.bubble.right", title: tr("Ask me", "Frag mich"),
                     body: tr("Tap the bar above the tabs and pick a question. I answer on your iPhone. Nothing is sent unless you turn Claude on in Settings.",
                              "Tippe auf die Leiste über den Tabs und wähle eine Frage. Ich antworte auf deinem iPhone. Gesendet wird nur etwas, wenn du in den Einstellungen Claude einschaltest."),
                     macBody: tr("Click Ask Hera in the sidebar and pick a question.", "Klicke in der Seitenleiste auf „Frag Hera“ und wähle eine Frage."),
                     goal: .isTrue(\.isBuddyOpen)),
            TourStep(id: "presence", since: 2, symbol: "slider.horizontal.3", title: tr("As much of me as you like", "So viel von mir, wie du magst"),
                     body: tr("Tap the gear on Home, then Hera Buddy. There you choose how much of me you see: visible, small or quiet. When I am quiet, I only speak if you ask me.",
                              "Tippe auf der Startseite auf das Zahnrad und dann auf „Hera Buddy“. Dort wählst du, wie viel du von mir siehst: sichtbar, klein oder ruhig. Bin ich ruhig, spreche ich nur, wenn du mich fragst."),
                     macBody: tr("Click the gear on Home, then Hera Buddy. There you choose how much of me you see: visible, small or quiet. When I am quiet, I only speak if you ask me.",
                                 "Klicke auf der Startseite auf das Zahnrad und dann auf „Hera Buddy“. Dort wählst du, wie viel du von mir siehst: sichtbar, klein oder ruhig. Bin ich ruhig, spreche ich nur, wenn du mich fragst."),
                     goal: .isTrue(\.isSettingsOpen)),
            TourStep(id: "morning", since: 3, symbol: "sun.horizon", title: tr("Your night, once you're up", "Deine Nacht, sobald du wach bist"),
                     body: tr("I notice by myself when you wake up. A few minutes later I send you one message with your sleep, your recovery and your body signals. In Settings under Notifications you choose what's in it.",
                              "Ich merke selbst, wenn du aufwachst. Ein paar Minuten später schicke ich dir eine einzige Mitteilung mit Schlaf, Erholung und Körpersignalen. Was drinsteht, wählst du in den Einstellungen unter „Mitteilungen“."),
                     macBody: tr("Your iPhone notices when you wake up. A few minutes later it sends you one message with your sleep, your recovery and your body signals.",
                                 "Dein iPhone merkt, wenn du aufwachst. Ein paar Minuten später schickt es dir eine einzige Mitteilung mit Schlaf, Erholung und Körpersignalen.")),
            TourStep(id: "yours", symbol: "star.fill", title: tr("Make it yours", "Mach es zu deinem"),
                     body: tr("On any metric, tap the star to keep it on Home. “Arrange” at the end of Home moves or hides cards.",
                              "Tippe bei einem Messwert auf den Stern, dann bleibt er auf der Startseite. Mit „Anordnen“ ganz unten verschiebst oder versteckst du Karten."),
                     goal: .changed(\.favourites)),
            TourStep(id: "wrist", symbol: "applewatch", title: tr("On your wrist", "An deinem Handgelenk"),
                     body: tr("The watch app shows your scores, asks the journal questions and guides your breathing. Add Hera to a watch face, and the widgets to your Home and Lock Screen.",
                              "Die Uhr-App zeigt deine Werte, stellt die Journal-Fragen und führt dich beim Atmen. Leg Hera auf ein Zifferblatt und die Widgets auf Start- und Sperrbildschirm.")),
        ]
    }
}
