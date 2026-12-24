import Testing
@testable import HeraBase

@Suite("Short signs as words for VoiceOver")
struct SpokenTextTests {
    @Test("English", arguments: [
        ("Ø 8,420 · 7 d", "average 8,420 · 7 days"), ("max 79", "highest 79"), ("min 1", "lowest 1"), ("≈ 18%", "about 18%"), ("±25m", "plus or minus 25 minutes"),
        ("≥ 8,000", "at least 8,000"), ("≤ 23:00", "at most 23:00"), ("< 5", "below 5"), ("> 5", "above 5"), ("48–69 ms", "48 to 69 ms"),
        ("7h 25m – 8h 40m", "7 hours 25 minutes to 8 hours 40 minutes"), ("−0.5 – +0.5 °C", "−0.5 to +0.5 °C"), ("23:10–06:40", "23:10 to 06:40"),
        ("10,388 / day", "10,388 a day"), ("3 / night", "3 a night"), ("3/5", "3 of 5"), ("5/5 ✓", "5 of 5 done"), ("1,820 / 2,400 kcal", "1,820 of 2,400 kcal"),
        ("6h 50m / 8h", "6 hours 50 minutes of 8 hours"), ("40% / 60%", "40% of 60%"), ("2× awake", "2 times awake"), ("1× awake", "once awake"), ("1 d", "1 day"),
        ("1h 1m", "1 hour 1 minute"), ("1–7 December", "1 to 7 December"), ("–", "no value"), ("…", "still calculating"), ("1.0×", "1.0 times"),
    ])
    func english(short: String, words: String) {
        #expect(HeraFormat.spoken(short) == words)
        #expect(HeraFormat.spoken(short.replacing(" ", with: "\u{00A0}")).replacing("\u{00A0}", with: " ") == words, "with spaces that don't break")
    }

    @Test("German", arguments: [
        ("Ø 8.420 · 7 T", "Durchschnitt 8.420 · 7 Tage"), ("max 79", "Höchstwert 79"), ("min 1", "Tiefstwert 1"), ("≈ 18 %", "ungefähr 18 %"), ("±25m", "plus minus 25 Minuten"),
        ("≥ 8.000", "mindestens 8.000"), ("≤ 23:00", "höchstens 23:00"), ("< 5", "unter 5"), ("> 5", "über 5"), ("48–69 ms", "48 bis 69 ms"),
        ("−0,5 – +0,5 °C", "−0,5 bis +0,5 °C"), ("10.388 / Tag", "10.388 am Tag"), ("3 / Nacht", "3 pro Nacht"), ("5/5 ✓", "5 von 5 erledigt"),
        ("1.820 / 2.400 kcal", "1.820 von 2.400 kcal"), ("6h 50m / 8h", "6 Stunden 50 Minuten von 8 Stunden"), ("2× wach", "2-mal wach"), ("1× wach", "einmal wach"),
        ("1 T", "1 Tag"), ("1.–7. Dezember", "1. bis 7. Dezember"), ("–", "kein Wert"), ("…", "wird noch berechnet"),
    ])
    func german(short: String, words: String) { HeraLanguage.$forced.withValue(true) { #expect(HeraFormat.spoken(short) == words) } }

    @Test("What is no sign stays as it is", arguments: ["46.1 ml/kg/min", "5:12 /km", "12 min", "45 min 30", "Run", "Max and Mina", "58 ms", "VO₂max", ""])
    func unchanged(text: String) {
        #expect(HeraFormat.spoken(text) == text)
        HeraLanguage.$forced.withValue(true) { #expect(HeraFormat.spoken(text) == text) }
    }
}
