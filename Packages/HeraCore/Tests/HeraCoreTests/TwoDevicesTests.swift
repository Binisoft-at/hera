import Foundation
import Testing
@testable import HeraCore

/// iCloud keeps no value unique, so two devices can each have made a record for the same day or setting.
@Suite("What two devices entered comes together")
struct TwoDevicesTests {
    private let day = DayKey(year: 2026, month: 12, day: 22)
    private let earlier = Date(timeIntervalSince1970: 1_790_000_000), later = Date(timeIntervalSince1970: 1_790_000_600)

    @Test("A day's note keeps what only one device knows")
    func notes() {
        let phone = DayNoteValue(checkIn: CheckIn(energy: 4, mood: 2), choice: DayModeChoice(.sick), text: "Slept badly.", changedAt: earlier)
        let tablet = DayNoteValue(checkIn: CheckIn(body: 3, mood: 5), text: "Rain.", changedAt: later)
        let both = DayNoteValue(checkIn: CheckIn(energy: 4, body: 3, mood: 5), choice: DayModeChoice(.sick), text: "Slept badly.\nRain.", changedAt: later)
        #expect(phone.merged(with: tablet) == both && tablet.merged(with: phone) == both)
        // Doing it again adds nothing.
        #expect(both.merged(with: phone) == both)
        #expect(tablet.merged(with: DayNoteValue(changedAt: earlier)) == tablet)
        #expect(DayNoteValue(changedAt: later).merged(with: phone).text == "Slept badly.")
    }

    @Test("An old answer from the watch doesn't replace a kind of day chosen after it")
    func lateAnswer() {
        let sick = DayNoteValue(choice: DayModeChoice(.sick), changedAt: later), normal = DayNoteValue(choice: DayModeChoice(.normal), changedAt: later)
        #expect(sick.overrules(.no, from: earlier) && normal.overrules(.yes, from: earlier))
        // What says the same is kept, and so is taking an answer back.
        #expect(!sick.overrules(.yes, from: earlier) && !normal.overrules(.no, from: earlier) && !sick.overrules(nil, from: earlier))
        // Said after the choice, it is the newest word.
        #expect(!sick.overrules(.no, from: later) && !sick.overrules(.no, from: later + 60))
        #expect(!DayNoteValue(text: "Rain.", changedAt: later).overrules(.no, from: earlier), "a note alone is no choice")
    }

    @Test("The first day that another device changed")
    func firstDay() {
        let coffee = JournalAnswer(day: day, factorID: "caffeine", value: .amount(1), changedAt: earlier)
        var changed = coffee
        changed.value = .amount(2)
        let old = JournalAnswer(day: day - 400, factorID: "alcohol", value: .no, changedAt: earlier)
        let note = [day - 3: DayNoteValue(text: "Rain.", changedAt: earlier)]
        #expect(JournalChange.firstDay([coffee, old], [old, coffee], notes: note, note) == nil)
        #expect(JournalChange.firstDay([coffee], [changed], notes: [:], [:]) == day)
        #expect(JournalChange.firstDay([coffee, old], [coffee], notes: [:], [:]) == day - 400)
        #expect(JournalChange.firstDay([coffee], [changed], notes: note, [:]) == day - 3)
    }

    @Test("A new device's first change doesn't replace the arranged home page")
    func layout() {
        let group = OwnGroup(title: "Heart", metrics: [.hrv])
        var old = HomeLayout()
        old.cards = Array(old.cards.reversed())
        old.hidden = [.timeline]
        old.favourites = [.hrv, .weight, .sleepBank]
        old.groups = [group]
        old.labUnits = ["ldl": "mg/dl", "crp": "mg/l"]
        var new = HomeLayout()
        #expect(new.merged(withOlder: old) == old && old.merged(withOlder: new) == old)
        new.favourites = [.steps, .vo2Max, .exerciseMinutes, .restingHeartRate]
        new.labUnits = ["ldl": "mmol/l"]
        let both = new.merged(withOlder: old)
        #expect(both.cards == old.cards && both.hidden == [.timeline] && both.groups == [group])
        // The sleep bank was removed on the new one, resting heart rate added.
        #expect(both.favourites == [.hrv, .weight, .restingHeartRate])
        #expect(both.labUnits == ["ldl": "mmol/l", "crp": "mg/l"])
    }

    @Test("A group with a Health Score survives a device that still runs version 8")
    func groups() throws {
        // Version 8 reads `metrics` strictly and drops every group when one name is unknown to it.
        struct Old: Codable { var id: UUID, title: String, symbol: String, metrics: [String], isOnHome: Bool }
        let group = OwnGroup(title: "Mine", metrics: [.healthScore, .hrv, .soulScore, .steps], isOnHome: true), data = try JSONEncoder().encode([group])
        let old = try JSONDecoder().decode([Old].self, from: data)
        #expect(old.map(\.metrics) == [["hrv", "steps"]] && old.first?.title == "Mine" && old.first?.isOnHome == true)
        #expect(try JSONDecoder().decode([OwnGroup].self, from: data) == [group])
        // What the old one writes back has lost only what it didn't know.
        #expect(try JSONDecoder().decode([OwnGroup].self, from: JSONEncoder().encode(old)).first?.metrics == [.hrv, .steps])
        let newer = #"[{"id":"\#(UUID().uuidString)","title":"A","symbol":"star","metrics":["hrv","somethingNew"],"isOnHome":false}]"#
        #expect(try JSONDecoder().decode([OwnGroup].self, from: Data(newer.utf8)).first?.metrics == [.hrv])
    }

    @Test("A layout from a newer version is read as far as it is known")
    func unknownCards() throws {
        let layout = try JSONDecoder().decode(HomeLayout.self, from: Data(#"{"cards":["tonight","somethingNew","plan"],"hidden":["plan","x"],"favourites":["hrv","nope"]}"#.utf8))
        #expect(layout.cards.first == .health && layout.cards.filter { [.tonight, .plan].contains($0) } == [.tonight, .plan] && layout.cards.count == HomeCard.allCases.count)
        #expect(layout.hidden == [.plan] && layout.favourites == [.hrv] && layout.groups.isEmpty)
    }
}
