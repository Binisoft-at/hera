import CircleCore
import Foundation
import HeraBase
import Testing
@testable import HeraCore

@Suite("The words of sharing")
struct CircleTextsTests {
    private static let vienna = TimeZone(identifier: "Europe/Vienna")!
    private static let now = CircleCardTests.now

    /// Everything a person can read, in the language that is on.
    private static var all: [String] {
        let errors: [CircleError] = [.unreadable, .newerVersion, .otherApp, .expired, .wrongKey, .old, .tooLarge]
        let fixed = [CircleTexts.ownInvitation, CircleTexts.ownFile, CircleTexts.unknown, CircleTexts.taken, CircleTexts.alreadyTaken("Jonas"), CircleTexts.answeredBefore("Jonas"), CircleTexts.brokenInvitation, CircleTexts.notSaved, CircleTexts.ended("Jonas"),
                     CircleTexts.sendingAnswer, CircleTexts.sendingAnswerHint, CircleTexts.codeHint("Jonas"), CircleTexts.nothingYet("Jonas"), CircleTexts.waiting(for: "Jonas"),
                     CircleTexts.notFromHere, CircleTexts.shareFromHere, CircleTexts.silent, CircleTexts.silentHint]
        return CircleTopic.allCases.map(\.title) + CircleTopic.allCases.compactMap(\.note) + CircleTopic.Group.allCases.map(\.title)
            + CircleSpan.allCases.flatMap { [$0.title, $0.spokenTitle] } + errors.map(\.text.text) + fixed.map(\.text)
            + CircleTexts.steps.map(\.text) + [true, false].flatMap(CircleTexts.consent).map(\.text.text) + [CircleTexts.title]
    }

    @Test("Every sentence is there in both languages")
    func bothLanguages() {
        let german = HeraLanguage.$forced.withValue(true) { Self.all }, english = HeraLanguage.$forced.withValue(false) { Self.all }
        #expect(german.count == english.count && !german.contains("") && !english.contains(""))
        for (de, en) in zip(german, english) where en.count > 20 { #expect(de != en) }
        #expect(!(german + english).contains { $0.contains("Hera-Server") || $0.contains("Hera server") })
        #expect(!german.contains { $0.contains(" Sie ") && !$0.contains("kann") })
    }

    @Test("Only with a relay is there talk of a server, and that asks once more")
    func consent() {
        func names(relay: Bool) -> Bool { CircleTexts.consent(relay: relay).contains { $0.text.en.contains("server") || $0.text.de.contains("Server") } }
        #expect(names(relay: true) && !names(relay: false))
        #expect(CircleTexts.consentVersion(relay: true) > CircleTexts.consentVersion(relay: false))
        #expect(CircleTexts.consent(relay: false).contains { $0.text.de.contains("Geist und Seele") && $0.text.de.contains("Tagebuch") })
    }

    @Test("What goes out by itself, where it lies and for how long is said before the yes")
    func consentWithRelay() {
        let points = CircleTexts.consent(relay: true)
        #expect(points.contains { ["by herself", "Binisoft", "Cloudflare", "EU", "30 days"].allSatisfy($0.text.en.contains) })
        #expect(points.contains { ["von selbst", "Binisoft", "Cloudflare", "EU", "30 Tage"].allSatisfy($0.text.de.contains) })
        // Picking a parcel up deletes nothing on the relay.
        #expect(!points.contains { $0.text.en.contains("picked up") || $0.text.de.contains("abgeholt") })
    }

    @Test("A choice in one line")
    func summary() {
        HeraLanguage.$forced.withValue(true) {
            #expect(CircleChoice(topics: [.sleep, .recovery], span: .week).summary == "Erholung, Schlaf · 7 Tage")
            #expect(CircleChoice(topics: [.mind], span: .today).summary == "Geist · Nur heute")
            #expect(CircleChoice.nothing.summary == "nichts")
            #expect(CircleChoice(topics: [.goals]).summary == "nichts", "the switch alone shows no goal")
        }
    }

    @Test("How old something is")
    func ago() {
        // 15:00 in Vienna, a Tuesday
        func ago(_ minutes: Double) -> String { CircleTexts.ago(Self.now - minutes * 60, now: Self.now, timeZone: Self.vienna) }
        HeraLanguage.$forced.withValue(true) {
            #expect([ago(0), ago(-5), ago(12), ago(59)] == ["gerade eben", "gerade eben", "vor 12 Min.", "vor 59 Min."])
            #expect(ago(180) == "heute, 12:00" && ago(17 * 60) == "gestern, 22:00" && ago(3 * 1_440) == "Samstag, 15:00" && ago(12 * 1_440) == "3. Dezember")
            #expect(CircleTexts.until(Self.now + 86_400, now: Self.now, timeZone: Self.vienna) == "morgen, 15:00")
            #expect(CircleTexts.until(Self.now + 3 * 86_400, now: Self.now, timeZone: Self.vienna) == "Freitag, 15:00")
        }
    }

    @Test("What stands under a name")
    func status() {
        func status(_ step: CircleLink.Step, _ card: CircleCard?) -> String { CircleTexts.status(step, card, name: "Jonas", now: Self.now, timeZone: Self.vienna) }
        HeraLanguage.$forced.withValue(true) {
            #expect(status(.waiting, nil) == "Du wartest auf Jonas" && status(.linked, nil) == "Noch nichts da")
            #expect(status(.linked, CircleCard(state: .paused, name: "Jonas", made: Self.now)) == "Macht gerade Pause")
            #expect(status(.linked, CircleCard(state: .sharing, name: "Jonas", made: Self.now)) == "Zeigt dir gerade nichts")
            #expect(status(.paused, CircleCardTests.card(CircleChoice(topics: [.sleep]))) == "gerade eben")
            #expect(status(.toConfirm, nil).contains("Jonas"))
            #expect(CircleTexts.status(.linked, nil, isSilent: true, name: "Jonas", now: Self.now) == "Seit über 30 Tagen nichts")
        }
    }
}
