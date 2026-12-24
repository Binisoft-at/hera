import Foundation
import Testing
@testable import HeraBase

@Suite("Short forms, countries and other apps")
struct ShortFormTests {
    private func german(_ body: () -> Void) { HeraLanguage.$forced.withValue(true, operation: body) }
    private func day(_ text: String) -> DayKey { DayKey(text)! }

    @Test("Two days as one span")
    func days() {
        #expect(HeraFormat.days(day("2026-12-01"), day("2026-12-07")) == "1–7 December")
        #expect(HeraFormat.days(day("2026-11-28"), day("2026-12-04")) == "28 November – 4 December")
        #expect(HeraFormat.days(day("2026-12-28"), day("2027-01-03")) == "28 December 2026 – 3 January 2027")
        #expect(HeraFormat.days(day("2026-12-07"), day("2026-12-07")) == "7 December")
        german {
            #expect(HeraFormat.days(day("2026-12-01"), day("2026-12-07")) == "1.–7. Dezember")
            #expect(HeraFormat.days(day("2027-01-01"), day("2027-01-07"), withYear: true) == "1.–7. Jänner 2027")
        }
    }

    @Test("A unit both numbers share is said once")
    func ratio() {
        #expect(HeraFormat.ratio("1,820\u{00A0}kcal", "2,400\u{00A0}kcal") == "1,820\u{00A0}/\u{00A0}2,400\u{00A0}kcal")
        #expect(HeraFormat.ratio("40%", "60%") == "40\u{00A0}/\u{00A0}60%")
        #expect(HeraFormat.ratio("7h 12m", "8h 10m") == "7h 12m\u{00A0}/\u{00A0}8h 10m")
        #expect(HeraFormat.ratio("3", "5") == "3\u{00A0}/\u{00A0}5")
    }

    @Test("The hour below a chart has two digits")
    func axis() { #expect(ClockTime(minutes: 360).axisText == "06" && ClockTime(minutes: 1_320).axisText == "22") }

    @Test("Short titles are shorter, all others stay as they are")
    func titles() {
        for metric in MetricID.allCases {
            #expect(metric.shortTitle.count <= metric.title.count, "\(metric)")
            german { #expect(metric.shortTitle.count <= metric.title.count, "\(metric)") }
        }
        #expect(MetricID.steps.shortTitle == "Steps" && MetricID.sleepingHeartRate.shortTitle == "Sleeping HR")
        #expect(MetricID.allCases.filter { !$0.canBeGoal } == [.healthScore, .bodyScore, .mindScore, .soulScore])
    }

    @Test("Who doesn't have the other app reads the other sentence")
    func alone() throws {
        let text = LocalText("Open Maria.", "Öffne Maria.", alone: .init(.maria, "Sit down for a minute.", "Setz dich kurz hin.")), plain = LocalText("Hello", "Hallo")
        SiblingApps.$forced.withValue([.maria]) { #expect(text.text == "Open Maria." && plain.text == "Hello") }
        SiblingApps.$forced.withValue([.nina]) {
            #expect(text.text == "Sit down for a minute." && plain.text == "Hello")
            german { #expect(text.text == "Setz dich kurz hin.") }
        }
        #expect(try JSONDecoder().decode(LocalText.self, from: Data(#"{"en":"Hello","de":"Hallo"}"#.utf8)) == plain)
        #expect(try JSONDecoder().decode(LocalText.self, from: JSONEncoder().encode(text)) == text)
    }

    @Test("Numbers of an app the person doesn't have aren't offered while they are empty")
    func offered() {
        SiblingApps.$forced.withValue([]) {
            #expect(!MetricID.tasksDone.isOffered(hasData: false) && MetricID.tasksDone.isOffered(hasData: true) && MetricID.steps.isOffered(hasData: false))
        }
        SiblingApps.$forced.withValue([.theo]) { #expect(MetricID.focusUnits.isOffered(hasData: false) && !MetricID.spending.isOffered(hasData: false)) }
    }

    @Test("An app stays known until everything is deleted")
    func remembered() {
        SiblingApps.forget()
        defer { SiblingApps.forget() }
        SiblingApps.remember([.maria, .thalia])
        SiblingApps.remember([.george])
        #expect(SiblingApps.known == [.george, .maria, .thalia] && SiblingApps.knows(.thalia) && !SiblingApps.knows(.nina))
        #expect(UserDefaults.standard.stringArray(forKey: "hera.siblings") == ["george", "maria", "thalia"])
        SiblingApps.forget()
        #expect(SiblingApps.known.isEmpty && UserDefaults.standard.stringArray(forKey: "hera.siblings") == nil)
    }

    @Test("Phone numbers only where they are certain")
    func help() {
        HeraRegion.$forced.withValue("AT") {
            #expect(HeraRegion.isOne(of: "DE", "AT") && HelpNumbers.current.emergencyText == "144" && HelpNumbers.current.crisis?.number == "142")
        }
        HeraRegion.$forced.withValue("ZZ") {
            #expect(HelpNumbers.current.emergency.isEmpty && HelpNumbers.current.crisis == nil && HelpNumbers.current.emergencyText == "your local emergency number")
        }
        #expect(HelpNumbers.dial("0800 810 013") == "0800810013")
    }

    @Test("Every sign has a word in both languages")
    func signs() {
        #expect(Set(StatSign.all).count == StatSign.all.count)
        for sign in StatSign.all { #expect(!sign.word.en.isEmpty && !sign.word.de.isEmpty) }
        #expect(Stat(.lowest, "1", detail: "03:30").spoken == "Lowest 1, 03:30")
    }
}
