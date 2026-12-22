import HeraBase

/// One heart rate zone in words. The borders repeat `HeartZone` of the load module, which this module can't import.
public struct ZoneGuide: Hashable, Sendable, Identifiable {
    /// 0 to 5.
    public var number: Int
    public var title: LocalText
    /// Share of the heart rate reserve, 0…1. Zone 5 ends at 1.
    public var lower: Double
    public var upper: Double
    public var feeling: LocalText
    public var goodFor: LocalText

    public init(number: Int, title: LocalText, lower: Double, upper: Double, feeling: LocalText, goodFor: LocalText) {
        self.number = number
        self.title = title
        self.lower = lower
        self.upper = upper
        self.feeling = feeling
        self.goodFor = goodFor
    }

    public var id: Int { number }

    /// "40 to 60%".
    public var rangeText: String {
        let low = HeraFormat.number(lower * 100), high = HeraFormat.number(upper * 100)
        if number == 0 { return tr("Below \(high)%", "Unter \(high)\u{00A0}%") }
        if number == 5 { return tr("From \(low)%", "Ab \(low)\u{00A0}%") }
        return tr("\(low) to \(high)%", "\(low) bis \(high)\u{00A0}%")
    }

    public static let all: [ZoneGuide] = [
        ZoneGuide(number: 0, title: both("Very light", "Sehr leicht"), lower: 0, upper: 0.30,
                  feeling: both("Strolling, cooking, stretching. You hardly notice it.", "Schlendern, kochen, dehnen. Du merkst es kaum."),
                  goodFor: both("Everyday movement and warming up. It only counts as zone time in a workout.",
                                "Bewegung im Alltag und Aufwärmen. Als Zonenzeit zählt sie nur im Training.")),
        ZoneGuide(number: 1, title: both("Light", "Leicht"), lower: 0.30, upper: 0.40,
                  feeling: both("An easy walk. You could sing.", "Gemütliches Gehen. Du könntest singen."),
                  goodFor: both("Recovery on easy days and long hikes.", "Erholung an leichten Tagen und lange Wanderungen.")),
        ZoneGuide(number: 2, title: both("Moderate", "Moderat"), lower: 0.40, upper: 0.60,
                  feeling: both("Brisk walking or slow running. Talking works, singing doesn't.",
                                "Zügiges Gehen oder langsames Laufen. Reden geht, Singen nicht mehr."),
                  goodFor: both("The base of your endurance. Most of your cardio may happen here.",
                                "Die Basis deiner Ausdauer. Hier darf der Großteil deines Cardio-Trainings liegen.")),
        ZoneGuide(number: 3, title: both("Hard aerobic", "Intensiv"), lower: 0.60, upper: 0.80,
                  feeling: both("Steady running. You only get out short sentences.", "Gleichmäßiges flottes Laufen. Du bringst nur kurze Sätze heraus."),
                  goodFor: both("More endurance in less time. These minutes count double for the weekly 150.",
                                "Mehr Ausdauer in weniger Zeit. Für die 150 Minuten pro Woche zählen sie doppelt.")),
        ZoneGuide(number: 4, title: both("Threshold", "Schwelle"), lower: 0.80, upper: 0.90,
                  feeling: both("Hard. Single words are all you can say.", "Anstrengend. Mehr als einzelne Wörter gehen nicht."),
                  goodFor: both("Intervals of three to eight minutes, once or twice a week.", "Intervalle von drei bis acht Minuten, ein- bis zweimal pro Woche.")),
        ZoneGuide(number: 5, title: both("Maximum", "Maximal"), lower: 0.90, upper: 1,
                  feeling: both("All out. You can hold it for a few minutes at most.", "Alles, was geht. Das hältst du höchstens ein paar Minuten."),
                  goodFor: both("Short, very hard intervals when you feel well, trained and rested.",
                                "Kurze, sehr harte Intervalle, wenn du dich gesund, trainiert und ausgeruht fühlst.")),
    ]

    public static let explanation = both(
        "Zones are shares of the range between your resting and your maximum heart rate. Two people with the same pulse can therefore be in different zones.",
        "Die Zonen sind Anteile des Bereichs zwischen deinem Ruhepuls und deinem Maximalpuls. Zwei Menschen mit demselben Puls können darum in verschiedenen Zonen sein.")

    public static let example = both(
        "With a resting pulse of 55 and a maximum of 185, zone 2 goes from 107 to 132 and zone 4 starts at 159.",
        "Mit Ruhepuls 55 und Maximalpuls 185 geht Zone 2 von 107 bis 132, und Zone 4 beginnt bei 159.")

    public static let weeklyMinutes = both(
        "For the advice of 150 minutes a week, minutes in zone 2 count once and minutes in zones 3 to 5 count twice.",
        "Für den Rat zu 150 Minuten pro Woche zählen Minuten in Zone 2 einfach und Minuten in den Zonen 3 bis 5 doppelt.")

    public static let sources: [GuideSource] = [.exerciseZones, .maxHeartRate]
}
