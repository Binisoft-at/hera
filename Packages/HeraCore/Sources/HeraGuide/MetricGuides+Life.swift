import HeraBase

/// Numbers from the other Binisoft apps. They explain days, they don't rate them.
extension MetricGuide {
    static let tasksDone = MetricGuide(
        .tasksDone,
        whatItIs: both("How many tasks you finished in Theo today.", "Wie viele Aufgaben du heute in Theo erledigt hast."),
        whyItMatters: both("Next to sleep and energy you see which days give you momentum. It is a look at your life, not a mark for your work.",
                           "Neben Schlaf und Energie siehst du, welche Tage dir Schwung geben. Es ist ein Blick auf dein Leben und keine Note für deine Arbeit."),
        tipKind: .watch,
        howToImprove: [
            tip("bolt", "Compare it with your energy", "Vergleich sie mit deiner Energie",
                "Do you get more done after good nights? The journal can show it.",
                "Schaffst du nach guten Nächten mehr? Das Journal kann es dir zeigen."),
            tip("moon.stars", "Look at late evenings", "Schau auf späte Abende",
                "Tasks after 21:00 can go along with later sleep.",
                "Aufgaben nach 21 Uhr können mit späterem Einschlafen einhergehen."),
            tip("checkmark.circle", "Few can be plenty", "Wenige können genug sein",
                "One important task is worth more than ten small ones.",
                "Eine wichtige Aufgabe ist mehr wert als zehn kleine."),
        ],
        howFast: both("New every day.", "Jeden Tag neu."),
        howHeraGetsIt: both("From Theo, through the shared folder on this device. Hera only uses the number and doesn't show what they are about.",
                            "Aus Theo, über den gemeinsamen Ordner auf diesem Gerät. Hera braucht nur die Anzahl und zeigt nicht, worum es geht."),
        goodToKnow: both("Tasks change no score. A full list never raises Stress, because Stress only looks at your body.",
                         "Aufgaben ändern keinen Wert. Eine volle Liste hebt nie den Stress, denn der schaut nur auf deinen Körper."))

    static let focusUnits = MetricGuide(
        .focusUnits,
        whatItIs: both("How long you worked with focus today, from your power hours in Theo. One power hour is 50 minutes of work.",
                       "Wie lange du heute konzentriert gearbeitet hast, aus deinen Power-Hours in Theo. Eine Power-Hour sind 50 Minuten Arbeit."),
        whyItMatters: both("Demanding mental work makes you tired, even while sitting. That's why it takes a little from your Energy.",
                           "Fordernde Kopfarbeit macht müde, auch im Sitzen. Darum nimmt sie ein wenig von deiner Energie."),
        tipKind: .watch,
        howToImprove: [
            tip("timer", "Breaks between the blocks", "Pausen zwischen den Blöcken",
                "In studies breaks of up to ten minutes go along with more energy afterwards.",
                "In Studien gehen Pausen bis zehn Minuten mit mehr Energie danach einher."),
            tip("sunrise", "Hard work first", "Schweres zuerst",
                "Most people concentrate best in the morning. Find your own time.",
                "Die meisten sind am Vormittag am konzentriertesten. Finde deine eigene Zeit."),
            tip("hand.raised", "Four hours are a lot", "Vier Stunden sind viel",
                "Hardly anyone can do much more deep work in a day.",
                "Viel mehr tiefe Arbeit schafft kaum jemand an einem Tag."),
        ],
        howFast: both("New every day.", "Jeden Tag neu."),
        howHeraGetsIt: both("From Theo, through the shared folder on this device. Each power hour takes about 2% of your remaining Energy, at most eight of them count.",
                            "Aus Theo, über den gemeinsamen Ordner auf diesem Gerät. Jede Power-Hour nimmt ungefähr 2 % deiner restlichen Energie, höchstens acht zählen."),
        goodToKnow: both("Focused work never changes Stress or Recovery on its own. How large the effect on Energy is differs a lot, so Hera keeps it small.",
                         "Konzentrierte Arbeit ändert Stress und Erholung nie von sich aus. Wie stark sie auf die Energie wirkt, ist sehr verschieden, darum bleibt der Anteil klein."),
        sources: [.mentalWork, .shortBreaks])

    static let spending = MetricGuide(
        .spending,
        whatItIs: both("What you spent today, from Finn, in euros.", "Was du heute ausgegeben hast, aus Finn, in Euro."),
        whyItMatters: both("Money and well-being belong to the same life. Perhaps your expensive days are the tired ones, or the happy ones.",
                           "Geld und Wohlbefinden gehören zum selben Leben. Vielleicht sind deine teuren Tage die müden, vielleicht die schönen."),
        tipKind: .watch,
        howToImprove: [
            tip("sparkle.magnifyingglass", "Look for patterns", "Such nach Mustern",
                "Do restaurant evenings go along with shorter nights? After some weeks you can see it.",
                "Gehen Abende im Restaurant mit kürzeren Nächten einher? Nach einigen Wochen siehst du es."),
            tip("square.and.pencil", "Log regularly in Finn", "Trag regelmäßig in Finn ein",
                "Days without an entry stay out, so the pattern stays honest.",
                "Tage ohne Eintrag bleiben draußen, so stimmt das Muster."),
            tip("eurosign.circle", "Mind the big bills", "Denk an große Rechnungen",
                "Rent or insurance on one day say nothing about your body.",
                "Miete oder Versicherung an einem Tag sagen nichts über deinen Körper."),
        ],
        howFast: both("New every day. A pattern needs several weeks.", "Jeden Tag neu. Ein Muster braucht mehrere Wochen."),
        howHeraGetsIt: both("From Finn, through the shared folder on this device. Only your own bookings in euros count.",
                            "Aus Finn, über den gemeinsamen Ordner auf diesem Gerät. Nur deine eigenen Buchungen in Euro zählen."),
        goodToKnow: both("Spending is only used for patterns in the journal and never changes a score.",
                         "Ausgaben dienen nur für Muster im Journal und ändern nie einen Wert."))
}
