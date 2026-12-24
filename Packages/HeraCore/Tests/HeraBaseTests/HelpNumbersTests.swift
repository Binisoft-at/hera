import Testing
@testable import HeraBase

@Suite("Numbers to call for help")
struct HelpNumbersTests {
    @Test("Every country", arguments: [
        ("AT", ["144", "112"], "142", "1450", "0800 810 013"), ("DE", ["112"], "116 123", "116117", "0800 8 31 31 31"), ("CH", ["144", "112"], "143", "", "0848 000 181"),
        ("GB", ["999", "112"], "116 123", "", ""), ("IE", ["112"], "116 123", "", ""), ("US", ["911"], "988", "", "1-800-784-8669"), ("CA", ["911"], "988", "", ""),
        ("AU", ["000"], "13 11 14", "1800 022 222", "13 7848"), ("NZ", ["111"], "1737", "0800 611 116", ""), ("NL", ["112"], "0800 0113", "", ""),
        ("FR", ["112"], "3114", "", ""), ("ES", ["112"], "024", "", ""), ("IT", ["112"], "", "", "800 554 088"),
    ])
    func countries(region: String, emergency: [String], crisis: String, health: String, quit: String) {
        let help = HelpNumbers(region: region)
        #expect(help.emergency == emergency && help.emergencyText == emergency[0])
        #expect((help.crisis?.number ?? "") == crisis && (help.health?.number ?? "") == health && (help.quitSmoking?.number ?? "") == quit)
        #expect(help.place != nil && help == HelpNumbers(region: region.lowercased()))
    }

    @Test("The rest of the EU, Iceland and Liechtenstein have 112 and nothing else")
    func europe() {
        for region in ["BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "GR", "HU", "IS", "LI", "LV", "LT", "LU", "MT", "PL", "PT", "RO", "SK", "SI", "SE"] {
            let help = HelpNumbers(region: region)
            #expect(help.emergency == ["112"] && help.crisis == nil && help.health == nil && help.quitSmoking == nil && help.place == nil, "\(region)")
        }
    }

    @Test("An unknown country has no number at all", arguments: [nil, "ZZ", "", "BR"])
    func unknown(region: String?) {
        let help = HelpNumbers(region: region)
        #expect(help.emergency.isEmpty && help.crisis == nil && help.health == nil && help.quitSmoking == nil && help.place == nil)
        #expect(help.emergencyText == "your local emergency number")
        HeraLanguage.$forced.withValue(true) { #expect(help.emergencyText == "deine örtliche Notrufnummer") }
    }

    @Test("Only digits are dialled, and the country can be set")
    func dial() {
        #expect(HelpNumbers.dial("1-800-784-8669") == "18007848669" && HelpNumbers.dial("0800 810 013") == "0800810013")
        HeraRegion.$forced.withValue("US") { #expect(HelpNumbers.current.emergency == ["911"]) }
    }
}
