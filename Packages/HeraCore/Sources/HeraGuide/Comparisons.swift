import HeraBase

/// Why Hera's number differs from the one in another app. Facts from the makers' own help pages, no judgement.
public struct ComparisonNote: Hashable, Sendable, Identifiable {
    public enum Maker: String, CaseIterable, Sendable, Identifiable {
        case apple, whoop, oura, bevel

        public var id: String { rawValue }

        public var name: String {
            switch self {
            case .apple: "Apple"
            case .whoop: "WHOOP"
            case .oura: "Oura"
            case .bevel: "Bevel"
            }
        }
    }

    public var maker: Maker
    /// The Hera metric the note belongs to.
    public var metric: MetricID
    public var text: LocalText
    public var sources: [GuideSource]

    public init(_ maker: Maker, _ metric: MetricID, _ text: LocalText, sources: [GuideSource]) {
        self.maker = maker
        self.metric = metric
        self.text = text
        self.sources = sources
    }

    public var id: String { "\(metric.rawValue).\(maker.rawValue)" }

    /// "Why Hera's number differs from Apple".
    public var title: String {
        tr("Why Hera's number differs from \(maker.name)", "Warum Hera etwas anderes zeigt als \(maker.name)")
    }

    public static func notes(for metric: MetricID) -> [ComparisonNote] { all.filter { $0.metric == metric } }

    /// The reasons that hold for every score, for the top of the page.
    public static let reasons: [GuideTip] = [
        tip("function", "Every maker has a different formula", "Jeder Hersteller hat eine andere Formel",
            "There is no standard for recovery or strain. In a review of 14 such scores no maker had published all weights.",
            "Für Erholung oder Belastung gibt es keine Norm. In einer Übersicht über 14 solcher Werte hatte kein Hersteller alle Gewichtungen veröffentlicht."),
        tip("sensor.tag.radiowaves.forward", "Different devices measure differently", "Andere Geräte messen anders",
            "A ring, a band and a watch sit in different places and measure at different times.",
            "Ein Ring, ein Band und eine Uhr sitzen an verschiedenen Stellen und messen zu verschiedenen Zeiten."),
        tip("ruler", "Different comparisons", "Andere Vergleiche",
            "Some apps compare you with recommendations, others with other people. Hera mostly compares you with yourself.",
            "Manche Apps vergleichen dich mit Empfehlungen, andere mit anderen Menschen. Hera vergleicht dich meist mit dir selbst."),
        tip("chart.line.uptrend.xyaxis", "Compare the direction", "Vergleich die Richtung",
            "Stay with one app for one number. Whether it rises or falls says more than the exact value.",
            "Bleib für eine Zahl bei einer App. Ob sie steigt oder sinkt, sagt mehr als der genaue Wert."),
    ]

    private static func n(_ maker: Maker, _ metric: MetricID, _ en: String, _ de: String, _ sources: [GuideSource]) -> ComparisonNote {
        ComparisonNote(maker, metric, both(en, de), sources: sources)
    }

    public static let all: [ComparisonNote] = [
        n(.apple, .strain,
          "Apple has no daily strain. Its Training Load multiplies effort by minutes of your workouts and compares 7 with 28 days. Hera also counts movement without a workout and single sets.",
          "Apple hat keinen Belastungswert pro Tag. Die Trainingsbelastung dort nimmt Anstrengung mal Minuten deiner Trainings und vergleicht 7 mit 28 Tagen. Hera zählt auch Bewegung ohne Training und einzelne Sätze.",
          [.appleTrainingLoad]),
        n(.whoop, .strain,
          "WHOOP shows strain from 0 to 21 on a scale that gets steeper towards the top. Its exact formula isn't public. Hera goes from 0 to 100% and shows the points behind it.",
          "WHOOP zeigt die Belastung von 0 bis 21 auf einer Skala, die nach oben hin immer steiler wird. Die genaue Formel ist nicht öffentlich. Hera geht von 0 bis 100 % und zeigt die Punkte dahinter.",
          [.whoopStrain]),
        n(.bevel, .strain,
          "In Bevel strain can go above 100%. In Hera 100% is never quite reached, so a long race still leaves room.",
          "In Bevel kann die Belastung über 100 % gehen. In Hera werden 100 % nie ganz erreicht, darum bleibt auch bei einem langen Bewerb noch Luft.",
          [.bevelStrain]),
        n(.whoop, .recovery,
          "WHOOP uses HRV, resting heart rate, sleep, breathing rate, blood oxygen and skin temperature. The weights aren't published. Hera shows them: 35, 25, 25 and 15.",
          "WHOOP nutzt HRV, Ruhepuls, Schlaf, Atemfrequenz, Blutsauerstoff und Hauttemperatur. Die Gewichtungen sind nicht veröffentlicht. Hera zeigt sie: 35, 25, 25 und 15.",
          [.whoopRecovery]),
        n(.oura, .recovery,
          "Oura's Readiness has ten contributors from recovery, sleep and body balance, for example body temperature. The weights aren't published. Hera uses four and shows how much each of them counts.",
          "Die Readiness von Oura hat zehn Beiträge aus Erholung, Schlaf und Körperbalance, zum Beispiel die Körpertemperatur. Die Gewichtungen sind nicht veröffentlicht. Hera nutzt vier und zeigt, wie viel jeder davon zählt.",
          [.ouraReadiness]),
        n(.bevel, .recovery,
          "Bevel uses similar signals: sleep, HRV, resting heart rate, breathing rate, blood oxygen and temperature. In Hera your own feeling can count too, and an ordinary night is always 60%.",
          "Bevel nutzt ähnliche Signale: Schlaf, HRV, Ruhepuls, Atemfrequenz, Blutsauerstoff und Temperatur. In Hera kann auch dein eigenes Gefühl zählen, und eine gewöhnliche Nacht ergibt immer 60 %.",
          [.bevelRecovery]),
        n(.apple, .sleepScore,
          "Apple gives 50 points for duration, 30 for a steady bedtime and 20 for few interruptions. Hera gives 40, 20 and 25 and adds deep and REM sleep and falling asleep. Apps can't read Apple's score.",
          "Apple gibt 50 Punkte für die Dauer, 30 für eine feste Schlafenszeit und 20 für wenige Unterbrechungen. Hera gibt 40, 20 und 25 und dazu Punkte für Tief- und REM-Schlaf und das Einschlafen. Apples Wert können Apps nicht lesen.",
          [.appleSleepScore]),
        n(.whoop, .sleepScore,
          "WHOOP looks at hours against need, consistency, efficiency and stress in sleep. In Hera heart rate and stress at night count in Recovery and Stress, not in the Sleep score.",
          "WHOOP schaut auf Stunden im Vergleich zum Bedarf, Regelmäßigkeit, Effizienz und Stress im Schlaf. In Hera zählen Puls und Stress der Nacht bei Erholung und Stress, nicht im Schlafwert.",
          [.whoopSleep]),
        n(.oura, .sleepScore,
          "Oura uses seven contributors, with total sleep as the largest. The ring sits on the finger and recognises stages with its own method, so deep and REM minutes differ.",
          "Oura nutzt sieben Beiträge, der größte ist die gesamte Schlafdauer. Der Ring sitzt am Finger und erkennt Phasen mit einer eigenen Methode, darum unterscheiden sich Tief- und REM-Schlaf.",
          [.ouraSleep]),
        n(.bevel, .sleepScore,
          "Bevel compares your time with your goal and adds efficiency, stages and disruptions. Hera also rates the time of night and gives the stages only 10 points.",
          "Bevel vergleicht deine Dauer mit deinem Ziel und nimmt Effizienz, Phasen und Störungen dazu. Hera bewertet auch die Uhrzeit und gibt den Phasen nur 10 Punkte.",
          [.bevelSleep]),
        n(.bevel, .sleepBank,
          "Bevel looks at 7 days, Hera at 14 nights. In both, newer nights count more. In Hera one long night pays back two hours at most.",
          "Bevel schaut auf 7 Tage, Hera auf 14 Nächte. Bei beiden zählen neuere Nächte mehr. In Hera zahlt eine lange Nacht höchstens zwei Stunden zurück.",
          [.bevelSleepBank]),
        n(.whoop, .stress,
          "WHOOP shows stress from 0 to 3, from heart rate and HRV compared with your last 14 days. Hera goes from 0 to 100 and learns from up to 60 days. Both set movement aside.",
          "WHOOP zeigt Stress von 0 bis 3, aus Puls und HRV im Vergleich mit deinen letzten 14 Tagen. Hera geht von 0 bis 100 und lernt aus bis zu 60 Tagen. Beide lassen Bewegung weg.",
          [.whoopStress]),
        n(.bevel, .stress,
          "Both use heart rate and HRV. Hera's day starts with the night and ends with the next one, and calm sitting is set to about 25, so the numbers aren't the same.",
          "Beide nutzen Puls und HRV. Heras Tag beginnt mit der Nacht und endet mit der nächsten, und ruhiges Sitzen liegt bei ungefähr 25. Darum sind die Zahlen nicht gleich.",
          [.bevelStress]),
        n(.bevel, .energy,
          "Bevel's Energy Bank and Hera's Energy follow the same idea of a tank. Hera carries the rest of the day over into the night and doesn't use Recovery, so that nothing counts twice.",
          "Die Energy Bank von Bevel und Heras Energie folgen derselben Idee von einem Tank. Hera nimmt den Rest des Tages in die Nacht mit und lässt die Erholung draußen, damit nichts doppelt zählt.",
          [.bevelEnergy]),
        n(.bevel, .nutrition,
          "With a glucose sensor Bevel also uses glucose for its nutrition score. Hera keeps glucose separate, because sleep, stress and sport change it too.",
          "Mit einem Glukosesensor nutzt Bevel auch die Glukose für den Ernährungswert. Hera hält sie getrennt, denn auch Schlaf, Stress und Sport ändern sie.",
          [.bevelNutrition]),
        n(.whoop, .biologicalAge,
          "WHOOP Age uses nine values from the band and compares them with recommendations. Hera compares you with typical people of your age and can add blood values, so zero means something different.",
          "WHOOP Age nutzt neun Werte vom Band und vergleicht sie mit Empfehlungen. Hera vergleicht dich mit typischen Menschen in deinem Alter und kann Blutwerte dazunehmen. Null heißt also etwas anderes.",
          [.whoopAge]),
        n(.bevel, .cardioLoad,
          "Bevel compares the last 7 days with the last 6 weeks. Hera leaves the last 7 days out of the usual week, so a hard week isn't compared with itself.",
          "Bevel vergleicht die letzten 7 Tage mit den letzten 6 Wochen. Hera lässt die letzten 7 Tage in der üblichen Woche weg, damit eine harte Woche nicht mit sich selbst verglichen wird.",
          [.bevelLoad]),
        n(.apple, .cardioLoad,
          "Apple compares the effort of 7 days with 28 days. Hera uses your heart rate minute by minute and six weeks before this one.",
          "Apple vergleicht die Anstrengung von 7 Tagen mit 28 Tagen. Hera nimmt deinen Puls Minute für Minute und die sechs Wochen vor dieser.",
          [.appleTrainingLoad]),
        n(.apple, .hrv,
          "Apple's Health app shows single measurements over the whole day. Hera only uses the night and takes the middle value.",
          "Die Health-App von Apple zeigt einzelne Messungen über den ganzen Tag. Hera nimmt nur die Nacht und davon den mittleren Wert.",
          [.hrvWatch]),
        n(.bevel, .hrv,
          "Bevel shows RMSSD unless you change it. Hera uses RMSSD when your watch stored single heartbeats, else Apple's SDNN. Both are called HRV, but the numbers can't be compared.",
          "Bevel zeigt RMSSD, wenn du nichts anderes einstellst. Hera nimmt RMSSD, wenn deine Uhr einzelne Herzschläge gespeichert hat, sonst Apples SDNN. Beides heißt HRV, aber die Zahlen lassen sich nicht vergleichen.",
          [.bevelRecovery, .hrvWatch]),
    ]
}
