import BinisoftKitCore
import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraBuddy
import HeraJournal
import HeraPrograms
import HeraSleep

@Suite("Settings and the chat's small print")
struct SettingsLogicTests {
    static let day = DayKey(year: 2026, month: 12, day: 22)

    static func settings(cloud: Bool = false, consent: Bool = false, onDevice: Bool = true) -> BrainSettings {
        var settings = HeraCloud.standardSettings
        settings.usesCloud = cloud
        settings.usesOnDeviceModel = onDevice
        if consent { settings.consent = HeraCloud.consent(for: settings, on: day) }
        return settings
    }

    @Test("The line above the input field names who answers, and why Claude doesn't") func answerSource() {
        let ready = BrainAvailability(onDevice: .available, hasKey: true, isOnline: true, allowsCloud: true)
        let cloud = AnswerSource(settings: Self.settings(cloud: true, consent: true), availability: ready)
        #expect(cloud.brain == .cloud && cloud.note == nil)
        #expect(AnswerSource(settings: Self.settings(cloud: true, consent: true), availability: ready, isKeyRejected: true).note != nil)

        let device = AnswerSource(settings: Self.settings(), availability: ready)
        #expect(device.brain == .onDevice && device.note == nil)

        var notes: Set<String> = []
        for (settings, change) in [
            (Self.settings(cloud: true, consent: false), { (_: inout BrainAvailability) in }),
            (Self.settings(cloud: true, consent: true), { $0.hasKey = false }),
            (Self.settings(cloud: true, consent: true), { $0.isOnline = false }),
            (Self.settings(cloud: true, consent: true), { $0.allowsCloud = false }),
        ] as [(BrainSettings, (inout BrainAvailability) -> Void)] {
            var availability = ready
            change(&availability)
            let source = AnswerSource(settings: settings, availability: availability)
            #expect(source.brain == .onDevice)
            if let note = source.note { notes.insert(note) }
        }
        #expect(notes.count == 4)

        let off = AnswerSource(settings: Self.settings(), availability: BrainAvailability(onDevice: .turnedOff))
        #expect(off.brain == .templates && off.note == OnDeviceState.turnedOff.explanation)
        #expect(AnswerSource(settings: Self.settings(onDevice: false), availability: BrainAvailability(onDevice: .turnedOff)).note == nil)
    }

    @Test("A notice finds its failure again in both languages") func failures() {
        let failures: [ClaudeFailure] = [.keyRejected, .noCredit, .notAllowed, .modelNotFound, .tooLarge, .rateLimited(retryAfter: 20), .serverBusy, .badRequest,
                                         .offline, .connectionLost, .timedOut, .refused, .schemaFailed, .emptyAnswer, .unreadable, .tooManySteps, .cutOff, .unchecked]
        for german in [true, false] {
            for failure in failures {
                let text = HeraLanguage.$forced.withValue(german) { failure.text }
                // The language may have been changed since.
                let found = HeraLanguage.$forced.withValue(!german) { ClaudeFailure.behind(text) }
                #expect(found?.remedy == failure.remedy)
                #expect(found?.text == failure.text)
            }
        }
        #expect(ClaudeFailure.behind("Hera liest deine Daten noch.") == nil)
    }

    @Test("A settings page only saves what was changed on it") func merge() {
        let base = Person(profile: Profile(heightCm: 180, weightKg: 80), startedOn: Self.day)
        var edited = base, now = base
        edited.profile.heightCm = 181
        edited.nutrition.protein = 130
        edited.switchedOffNutrition = [.fruit]
        edited.sleep.windDownMinutes = 60
        // Meanwhile Apple Health brought a new weight, and another page an earlier bedtime.
        now.profile.weightKg = 79.4
        now.labNames = ["Leukos": "wbc"]
        now.take(edited, since: base)
        #expect(now.profile.heightCm == 181 && now.profile.weightKg == 79.4)
        #expect(now.nutrition.protein == 130 && now.switchedOffNutrition == [.fruit])
        #expect(now.sleep.windDownMinutes == 60 && now.labNames == ["Leukos": "wbc"])
        var cleared = now
        cleared.profile.heightCm = nil
        let before = now
        now.take(cleared, since: before)
        #expect(now.profile.heightCm == nil && now.profile.weightKg == 79.4)
    }

    @Test("A pregnancy is one fact: settings, lab values and Biological Age share it") func pregnancy() {
        var person = Person(profile: Profile(birthDay: DayKey(year: 1996, month: 3, day: 2), sex: .female), startedOn: Self.day)
        func isPaused() -> Bool {
            BioAgeEngine.evaluate(BioInputs(profile: person.profile, answers: person.answers), on: Self.day).status == .pregnancy
        }
        #expect(!person.isPregnant && !person.labPerson.isPregnant && !isPaused())
        let base = person
        var edited = person
        edited.setPregnant(true, on: Self.day)
        // The questionnaire was answered while the settings page was open.
        person.answers[.stress] = .choice("much", on: Self.day)
        person.take(edited, since: base)
        #expect(person.isPregnant && person.labPerson.isPregnant && isPaused() && person.answers[.stress] != nil)
        person.answers[.pregnant] = .choice("no", on: Self.day)
        #expect(!person.isPregnant && !person.labPerson.isPregnant && !isPaused())
        // The sex was corrected in the settings: the old answer pauses nothing.
        person.setPregnant(true, on: Self.day)
        person.profile.sex = .male
        #expect(!person.isPregnant && !person.labPerson.isPregnant && !isPaused())
    }

    @Test("Every field of the person is on one of the pages") func mergeIsComplete() throws {
        // A new field has to be added to `take(_:since:)` too, otherwise its page would not save.
        let fields = Mirror(reflecting: Person(startedOn: Self.day)).children.compactMap(\.label)
        #expect(fields.count == 13)
        #expect(Mirror(reflecting: Profile()).children.count == 8)
        #expect(Mirror(reflecting: SleepSettings()).children.count == 7)
        #expect(Mirror(reflecting: NutritionTargets()).children.count == 6)
    }

    @Test("Numbers can be typed with a comma or a point") func numbers() {
        HeraLanguage.$forced.withValue(true) {
            #expect(NumberInput.read("82,5") == 82.5 && NumberInput.read("82.5") == 82.5)
            #expect(NumberInput.read("1.850") == 1_850 && NumberInput.read("1.850,5") == 1_850.5)
            #expect(NumberInput.read("−250") == -250 && NumberInput.read("12,") == 12)
            #expect(NumberInput.text(82.5, decimals: 1) == "82,5" && NumberInput.text(80, decimals: 1) == "80" && NumberInput.text(1_850) == "1850")
        }
        HeraLanguage.$forced.withValue(false) {
            #expect(NumberInput.read("1,850") == 1_850 && NumberInput.read("0.5") == 0.5 && NumberInput.read("82,5") == 82.5)
            #expect(NumberInput.text(82.25, decimals: 2) == "82.25" && NumberInput.text(nil) == "")
        }
        for text in ["", "abc", "1.2.3", "1,2,3.4.5", "٣"] { #expect(NumberInput.read(text) == nil) }
        for value in [0.0, 5, 55.5, 1_234, 10_000] { #expect(NumberInput.read(NumberInput.text(value, decimals: 1)) == value) }
    }

    @Test("A week of sleep in as few lines as it needs") func sleepWeek() {
        HeraLanguage.$forced.withValue(true) {
            var sleep = SleepSettings()
            let early = SleepSettings.Morning(weekday: 1, wake: ClockTime(minutes: 390), bedtime: ClockTime(minutes: 1_350), alarm: true)
            let late = SleepSettings.Morning(weekday: 6, wake: ClockTime(minutes: 480), bedtime: ClockTime(minutes: 10), alarm: false)
            sleep.copy(early, to: [1, 2, 3, 4, 5])
            sleep.copy(late, to: [6, 7])
            #expect(sleep.weekLines == ["Mo–Fr, 22:30–06:30", "Sa–So, 00:10–08:00"])
            #expect(early.minutesInBed == 480 && late.minutesInBed == 470)
            sleep.set(SleepSettings.Morning(weekday: 3, wake: ClockTime(minutes: 420), bedtime: ClockTime(minutes: 1_350), alarm: true))
            #expect(sleep.weekLines.count == 4 && sleep.weekLines[1] == "Mi, 22:30–07:00")
            #expect(sleep.week.map(\.weekday) == Array(1...7))
            sleep.week = []
            #expect(sleep.fullWeek.count == 7)
        }
    }

    @Test("An exported journal can be imported again") func journalExport() {
        let now = Date(timeIntervalSince1970: 1_790_000_000), next = Self.day + 1
        let answers = [
            JournalAnswer(day: Self.day, factorID: "alcohol", value: .amount(2), changedAt: now),
            JournalAnswer(day: Self.day, factorID: "alcohol", value: .amount(1), changedAt: now - 60),
            JournalAnswer(day: Self.day, factorID: "lateMeal", value: .no, source: .copied, changedAt: now),
            JournalAnswer(day: next, factorID: "lateMeal", value: .yes, changedAt: now),
            JournalAnswer(day: next, factorID: "alcohol", value: .amount(3), source: .automatic, changedAt: now),
        ]
        let modes: [DayKey: DayModeChoice] = [Self.day: DayModeChoice(.sick), next: DayModeChoice(.normal)]
        let entries = JournalFile.entries(answers, notes: [next: "Ein Tag mit \"Komma\", und Umlauten: äöü", Self.day: ""], modes: modes)
        #expect(entries.count == 6 && Set(entries.compactMap(\.dayMode)) == Set(modes.values))
        let reading = HeraFileImporter.read(HeraFile(journal: entries).csv())
        #expect(Set(reading.file.journal) == Set(entries))
    }

    @Test("Daily values as a table for a spreadsheet") func dailyExport() {
        let series: [MetricID: MetricSeries] = [
            .hrv: MetricSeries([Self.day: 58.3, Self.day + 1: 61]), .timeAsleep: MetricSeries([Self.day: 452]), .bedtime: MetricSeries([Self.day + 1: 1_355]), .water: MetricSeries(),
        ]
        let table = CSV.parse(DataExport.daily(series), delimiter: ",").filter { $0.contains { !$0.isEmpty } }
        #expect(table.count == 3 && table.allSatisfy { $0.count == 4 })
        #expect(table[1][0] == "2026-12-22" && table[1].contains("58.3") && table[1].contains("452"))
        #expect(table[2][0] == "2026-12-23" && table[2].contains("61") && table[2].contains("22:35") && table[2].contains(""))
        #expect(CSV.parse(DataExport.daily([:]), delimiter: ",").first?.count == 1)
    }
}
