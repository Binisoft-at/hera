import Testing
@testable import HeraBase

@Suite("Signs before a number")
struct StatSignTests {
    @Test("Every sign has a word in both languages")
    func words() {
        for sign in StatSign.all { #expect(sign.word.en.count >= 3 && sign.word.de.count >= 3, "\(sign.word.en)") }
        #expect(Set(StatSign.all).count == StatSign.all.count)
    }

    @Test("VoiceOver hears words and no signs")
    func spoken() {
        for isGerman in [false, true] {
            HeraLanguage.$forced.withValue(isGerman) {
                for sign in StatSign.all {
                    for value in ["48–69\u{00A0}ms", "≈\u{00A0}18%", "3/5", "7h 25m – 8h 40m"] {
                        let spoken = Stat(sign, value, detail: "03:30").spoken
                        #expect(!spoken.contains { "Ø≈–/".contains($0) } && spoken.hasPrefix(sign.spoken) && spoken.hasSuffix(", 03:30"), "\(spoken)")
                    }
                }
            }
        }
        #expect(Stat(.lowest, "1", detail: "03:30").spoken == "Lowest 1, 03:30" && Stat(.average, "22").spoken == "Average 22")
    }
}
