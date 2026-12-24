import HeraBase

/// What one sign or short form in the app means.
public struct SignEntry: Hashable, Sendable, Identifiable {
    public var marks: [StatSign.Mark]
    public var title: LocalText
    public var meaning: LocalText

    init(_ marks: [StatSign.Mark], _ title: LocalText, _ meaning: LocalText) {
        self.marks = marks
        self.title = title
        self.meaning = meaning
    }

    public var id: String { title.en }
}

public struct SignGroup: Sendable, Identifiable {
    public var title: LocalText
    public var entries: [SignEntry]
    public var id: String { title.en }
}

/// The page "Signs and short forms". A sign that isn't explained here must not be used anywhere.
public enum SignGuide {
    public static var title: String { tr("Signs and short forms", "Zeichen und Abkürzungen") }

    private static func text(_ english: String, _ german: String) -> StatSign.Mark { .text(LocalText(english, german)) }
    private static func same(_ sign: String) -> StatSign.Mark { text(sign, sign) }

    public static let groups: [SignGroup] = [
        SignGroup(title: both("Numbers", "Zahlen"), entries: [
            SignEntry([StatSign.average.mark], both("Average", "Durchschnitt"),
                      both("The average of the time that stands next to it or above it.", "Der Durchschnitt der Zeit, die daneben oder darüber steht.")),
            SignEntry([StatSign.lowest.mark, StatSign.highest.mark], both("Lowest and highest", "Niedrigster und höchster Wert"),
                      both("Often with the time when it was measured.", "Oft mit der Uhrzeit, zu der er gemessen wurde.")),
            SignEntry([StatSign.usual.mark], both("Usually", "Sonst"),
                      both("What is usual for you: the middle of your last 60 days. It isn't an average, so a single outlier doesn't pull it along.",
                           "Was bei dir üblich ist: die Mitte deiner letzten 60 Tage. Kein Durchschnitt, darum zieht ein einzelner Ausreißer sie nicht mit.")),
            SignEntry([StatSign.target.mark], both("Target", "Ziel"),
                      both("Your target, or the range that counts as good.", "Dein Ziel, oder der Bereich, der als gut gilt.")),
            SignEntry([same("≈")], both("About", "Ungefähr"),
                      both("Estimated, predicted or not final yet.", "Geschätzt, vorausgesagt oder noch vorläufig.")),
            SignEntry([same("–")], both("No value", "Kein Wert"),
                      both("Nothing was measured, or I may not read it.", "Es wurde nichts gemessen, oder ich darf es nicht lesen.")),
            SignEntry([same("…")], both("Just a moment", "Einen Moment"),
                      both("I'm still calculating.", "Ich rechne noch.")),
        ]),
        SignGroup(title: both("Comparing", "Vergleiche"), entries: [
            SignEntry([.symbol("arrow.up"), .symbol("arrow.down")], both("More or less", "Mehr oder weniger"),
                      both("Compared with what is usual for you. Next to Ø: with the time before. An arrow is no judgement.",
                           "Als sonst bei dir. Neben Ø: als in der Zeit davor. Ein Pfeil ist kein Urteil.")),
            SignEntry([.symbol("arrow.right"), .symbol("arrow.left")], both("Later or earlier", "Später oder früher"),
                      both("Than usual, for times of the day.", "Als sonst, bei Uhrzeiten.")),
            SignEntry([.symbol("equal")], both("As usual", "Wie sonst"),
                      both("The difference is too small to matter.", "Der Unterschied ist zu klein, um etwas zu bedeuten.")),
            SignEntry([same("±")], both("Varies by", "Schwankt um"),
                      both("“±25m”: most days lie within 25 minutes of the middle.", "„±25m“: An den meisten Tagen liegst du höchstens 25 Minuten neben der Mitte.")),
        ]),
        SignGroup(title: both("Ranges and amounts", "Bereiche und Mengen"), entries: [
            SignEntry([same("48–69")], both("From, to", "Von, bis"), both("From 48 to 69.", "Von 48 bis 69.")),
            SignEntry([same("3/5")], both("Part of the whole", "So viele von allen"), both("3 of 5.", "3 von 5.")),
            SignEntry([same("✓")], both("Done", "Erledigt"), both("Nothing is left.", "Es ist nichts mehr offen.")),
            SignEntry([same("2×")], both("Times", "Mal"), both("Twice.", "Zweimal.")),
            SignEntry([same("≥"), same("≤")], both("At least, at most", "Mindestens, höchstens"),
                      both("“≤ 23:00” means until 23:00.", "„≤ 23:00“ heißt bis 23:00.")),
            SignEntry([same("<"), same(">")], both("Below, above", "Unter, über"), both("“< 5” means less than 5.", "„< 5“ heißt weniger als 5.")),
            SignEntry([text("7 d", "7 T")], both("Days", "Tage"), both("7 days.", "7 Tage.")),
        ]),
        SignGroup(title: both("Night and day", "Nacht und Tag"), entries: [
            SignEntry([StatSign.wokeUp.mark], both("Woke up", "Aufgewacht"), both("The end of your main night.", "Das Ende deiner Hauptnacht.")),
            SignEntry([StatSign.fellAsleep.mark], both("Fell asleep", "Eingeschlafen"),
                      both("With a time ahead: your bedtime tonight.", "Bei einer Zeit, die noch kommt: deine Schlafenszeit heute.")),
            SignEntry([StatSign.inBed.mark], both("In bed", "Im Bett"), both("The time from lying down to getting up.", "Die Zeit vom Hinlegen bis zum Aufstehen.")),
            SignEntry([StatSign.windDown.mark], both("Wind down", "Runterkommen"), both("When your evening gets quieter.", "Wann dein Abend ruhiger wird.")),
            SignEntry([StatSign.lightsOut.mark], both("Lights out", "Licht aus"), both("When you'd best switch off the light.", "Wann du am besten das Licht ausmachst.")),
            SignEntry([StatSign.alarm.mark], both("Alarm", "Wecker"), both("When it rings.", "Wann er läutet.")),
            SignEntry([StatSign.last.mark], both("Last value", "Letzter Wert"), both("When it was measured, or what it was.", "Wann er gemessen wurde, oder wie hoch er war.")),
            SignEntry([StatSign.now.mark], both("Now", "Jetzt"), both("The dot has the colour of its line in the chart.", "Der Punkt hat die Farbe seiner Linie im Diagramm.")),
            SignEntry([StatSign.evening.mark], both("At the end of the day", "Am Ende des Tages"), both("What is left, or was left, in the evening.", "Was am Abend übrig ist oder war.")),
            SignEntry([StatSign.taken.mark], both("Taken", "Getrunken"), both("All the caffeine of the day.", "Das ganze Koffein des Tages.")),
        ]),
        SignGroup(title: both("Workouts", "Trainings"), entries: [
            SignEntry([StatSign.duration.mark], both("Duration", "Dauer"), both("How long you were moving.", "Wie lange du in Bewegung warst.")),
            SignEntry([StatSign.distance.mark], both("Distance", "Distanz"), both("How far you went.", "Wie weit du gekommen bist.")),
            SignEntry([StatSign.pace.mark], both("Pace", "Tempo"), both("The average over the whole workout.", "Der Durchschnitt im ganzen Training.")),
            SignEntry([StatSign.burned.mark], both("Energy", "Energie"), both("The active energy of the workout.", "Die aktive Energie des Trainings.")),
        ]),
        SignGroup(title: both("At the top", "Oben in der Leiste"), entries: [
            SignEntry([.symbol("circle.dashed")], both("A small ring", "Ein kleiner Ring"),
                      both("I'm reading or calculating. Tap it and I tell you what.", "Ich lese oder rechne gerade. Tipp darauf, dann sage ich dir, was.")),
            SignEntry([.symbol("sparkles")], both("Sparkles", "Funken"),
                      both("Your earlier values were calculated again.", "Deine früheren Werte wurden neu berechnet.")),
            SignEntry([.symbol("lock.iphone")], both("A lock", "Ein Schloss"),
                      both("I'm waiting until your iPhone is unlocked.", "Ich warte, bis dein iPhone entsperrt ist.")),
        ]),
    ]
}
