import HeraBase

/// The page "Reading a blood test": what a range is, what fasting changes and why a value moves without a reason to worry.
public enum BloodTestGuide {
    public static var title: String { tr("Reading a blood test", "Einen Blutbefund lesen") }

    public static var intro: String {
        tr("A report is a list of numbers with a range next to each. These few points help you to read it calmly.",
           "Ein Befund ist eine Liste von Zahlen, daneben steht jeweils ein Bereich. Diese paar Punkte helfen dir, ihn in Ruhe zu lesen.")
    }

    public static let parts: [(title: LocalText, text: LocalText)] = [
        (LocalText("What the range is", "Was der Bereich ist"),
         LocalText("Usually it is the range in which 95 of 100 healthy people lie. So 5 of 100 healthy people are outside. For some values, such as cholesterol, it is a limit from a guideline instead. Every laboratory measures a little differently, so the range on your own report counts.",
                   "Meist ist es der Bereich, in dem 95 von 100 gesunden Menschen liegen. Also sind 5 von 100 Gesunden außerhalb. Bei manchen Werten, etwa Cholesterin, steht dort stattdessen eine Grenze aus einer Leitlinie. Jedes Labor misst ein wenig anders, darum zählt der Bereich auf deinem eigenen Befund.")),
        (LocalText("One value just outside", "Ein Wert knapp außerhalb"),
         LocalText("With 20 values on one report, one of them is often just outside, even in healthy people. A repeat a few weeks later shows whether it stays there.",
                   "Bei 20 Werten auf einem Befund liegt oft einer knapp außerhalb, auch bei Gesunden. Eine zweite Abnahme ein paar Wochen später zeigt, ob er dort bleibt.")),
        (LocalText("Fasting or not", "Nüchtern oder nicht"),
         LocalText("Blood sugar, insulin, triglycerides and iron change after a meal. Fasting usually means about 12 hours without food and a day without alcohol, and water is fine. For most blood fats it is often no longer needed. Ask when you make the appointment.",
                   "Blutzucker, Insulin, Triglyzeride und Eisen ändern sich nach dem Essen. Nüchtern heißt meist etwa 12 Stunden ohne Essen und einen Tag ohne Alkohol, Wasser ist erlaubt. Für die meisten Blutfette ist das oft nicht mehr nötig. Frag bei der Terminvereinbarung nach.")),
        (LocalText("Why values move", "Warum Werte schwanken"),
         LocalText("No value stays the same. Time of day, food, drinking, training, an infection and the measurement itself move it. Hera only speaks of a rise or a fall when the step is larger than this normal fluctuation.",
                   "Kein Wert bleibt gleich. Tageszeit, Essen, Trinken, Training, ein Infekt und die Messung selbst bewegen ihn. Hera spricht erst dann von steigend oder fallend, wenn der Schritt größer ist als diese übliche Schwankung.")),
        (LocalText("The direction counts", "Die Richtung zählt"),
         LocalText("Several tests over the years say more than one. A value that moves the same way each time is worth a question, even inside the range.",
                   "Mehrere Abnahmen über die Jahre sagen mehr als eine. Ein Wert, der sich jedes Mal in dieselbe Richtung bewegt, ist eine Frage wert, auch innerhalb des Bereichs.")),
        (LocalText("When to ask a doctor", "Wann du nachfragen solltest"),
         LocalText("Show a doctor a value that lies far outside or is outside twice in a row, and every value that worries you. Hera explains numbers, but it can't say what is behind them.",
                   "Zeig einer Ärztin oder einem Arzt einen Wert, der weit außerhalb oder zweimal hintereinander außerhalb liegt, und jeden, der dir Sorgen macht. Hera erklärt Zahlen, kann aber nicht sagen, was dahintersteckt.")),
    ]

    public static let before: [GuideTip] = [
        GuideTip("clock", LocalText("In the morning, always alike", "In der Früh, immer gleich"),
                 LocalText("The same laboratory and the same time of day make two reports comparable.",
                           "Dasselbe Labor und dieselbe Tageszeit machen zwei Befunde vergleichbar.")),
        GuideTip("figure.run", LocalText("No hard training before", "Davor kein hartes Training"),
                 LocalText("Hard training can move muscle and liver values for days. Take it easy for 2 to 3 days before. For CK and liver values skip heavy training you are not used to for a week.",
                           "Hartes Training kann Muskel- und Leberwerte tagelang bewegen. Mach 2 bis 3 Tage davor langsam. Bei CK und Leberwerten lass ungewohntes, schweres Krafttraining eine Woche davor weg.")),
        GuideTip("hourglass", LocalText("Sit for 15 minutes", "15 Minuten sitzen"),
                 LocalText("Standing up or lying down shifts water in the body and with it many values. Sit calmly before the test.",
                           "Aufstehen oder Hinlegen verschiebt Wasser im Körper und damit viele Werte. Sitz davor in Ruhe.")),
        GuideTip("pills", LocalText("Name what you take", "Sag, was du nimmst"),
                 LocalText("Medicines and supplements can change a value or its measurement. Biotin for hair or nails is one example: tell the laboratory. Don't stop any medicine on your own.",
                           "Medikamente und Nahrungsergänzung können einen Wert oder seine Messung verändern. Biotin für Haare oder Nägel ist ein Beispiel: Sag es dem Labor. Setz kein Medikament allein ab.")),
    ]

    public static let sources: [GuideSource] = [.labRanges, .labReportHelp, .bloodSampling, .bloodFatsWithoutFasting]
}
