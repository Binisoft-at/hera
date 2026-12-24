import Foundation
import Testing
@testable import HeraCore

/// What the rules of the sleep engine mean for a whole day in Hera.
@Suite("Sleep in the day")
struct SleepDayTests {
    static let last = DayRunTests.today - 1

    /// The last nights again, the newest only as an iPhone knows it: when somebody lay down and got up.
    static func records(notes: [DayKey: SleepNote] = [:]) throws -> (record: DayRecord, before: DayRecord, start: Date, end: Date) {
        let end = ClockTime("06:50")!.date(on: last, timeZone: DayRunTests.zone), start = end.addingTimeInterval(-8 * 3_600)
        var days = DayRunTests.demo.days.filter { $0.day <= last && $0.day > last - 60 }
        for index in days.indices { days[index].sleep.removeAll { $0.end > start.addingTimeInterval(-3 * 3_600) } }
        let at = try #require(days.firstIndex { $0.day == last - 1 })
        days[at].sleep.append(SleepSegmentRecord(start: start, end: end, stage: .inBed, sourceID: "com.apple.health.phone", sourceName: "Annas iPhone",
                                                 productType: "iPhone17,1"))
        var context = DayRunTests.context
        context.sleepNotes = notes
        let records = DayRunTests.records(days, last - 20...last, context: context)
        return (try #require(records[last]), try #require(records[last - 1]), start, end)
    }

    @Test func onlyTimeInBedGivesNoScore() throws {
        let (record, before, start, end) = try Self.records()
        #expect(record.night == nil && record.inBedOnly == SleepInBed(start: start, end: end, sourceName: "iPhone"))
        #expect(record.result(.sleep).value == nil && record[.timeAsleep] == nil && record[.timeInBed] == nil)
        #expect(!record.isEmpty && before.night != nil && before.inBedOnly == nil)
        let card = record.card(.sleep)
        #expect(card.summary == record.inBedOnly?.explanation && card.rows.isEmpty)
        HeraLanguage.$forced.withValue(true) { #expect(record.card(.sleep).summary.hasPrefix("iPhone hat für diese Nacht nur die Zeit im Bett")) }
        #expect(try JSONDecoder().decode(DayRecord.self, from: JSONEncoder().encode(record)) == record)
    }

    @Test func enteredTimesCountInstead() throws {
        let day = Self.last
        let note = SleepNote(lightsOut: ClockTime("23:00")!.date(on: day - 1, timeZone: DayRunTests.zone),
                             wokeUp: ClockTime("06:45")!.date(on: day, timeZone: DayRunTests.zone))
        let record = try Self.records(notes: [day: note]).record
        #expect(record.inBedOnly == nil && record.night?.asleepMinutes == 465 && record.night?.sourceName == nil)
        #expect(record.result(.sleep).value != nil)
        // Nobody wrote down breaks, so there is no "0 minutes awake".
        #expect(record.night?.awakeMinutes == nil && record[.awakeMinutes] == nil && record[.awakenings] == nil)
    }

    /// What `setSleepNote` asks for: the days from the noted one on are calculated again, and nothing before it.
    @Test func aNightEnteredThreeDaysLaterCountsFromThere() async throws {
        let demo = DemoHealth(count: 40, now: DayCalculatorTests.now, timeZone: DayCalculatorTests.zone), today = DayCalculatorTests.today, day = today - 3
        var days = demo.days
        for index in days.indices { days[index].sleep.removeAll { DayKey($0.end.addingTimeInterval(6 * 3_600), timeZone: DayCalculatorTests.zone) == day } }
        var inputs = DayCalculatorTests.inputs(demo)
        let store = MemoryDayStore(days: days), calculator = DayCalculator(store: store)
        let before = try await calculator.run(from: nil, inputs: inputs)
        #expect(before.records.first { $0.day == day }?.night == nil)
        let draft = SleepNoteDraft(day: day, note: nil, night: nil, inBed: nil, morning: SleepSettings.defaultWeek[0], timeZone: DayCalculatorTests.zone)
        inputs.person.sleepNotes[day.text] = draft.note()
        let after = try await calculator.run(from: day, inputs: inputs)
        #expect(after.records.count == 4 && after.records.first?.night?.usesNote == true && after.records.first?.night?.isJudged == true && after.records.first?.night?.score.value != nil)
        // The nights after it know about it, and the whole history would come to the same.
        #expect(after.records.last?.night?.bank.nights.contains { $0.day == day } == true)
        let whole = try await calculator.run(from: nil, inputs: inputs)
        #expect(whole.records.suffix(4).map(\.night) == after.records.map(\.night))
    }

    @Test func aStoredNightFromBeforeCanStillBeRead() throws {
        let record = try #require(DayRunTests.all.last { $0.record.night != nil }).record
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        var night = try #require(stored["night"] as? [String: Any]), timing = try #require(night["timing"] as? [String: Any])
        #expect(timing.removeValue(forKey: "usualWake") != nil)
        night["timing"] = timing
        stored["night"] = night
        let old = try JSONDecoder().decode(DayRecord.self, from: JSONSerialization.data(withJSONObject: stored))
        #expect(old.night?.timing.usualWake == nil && old.night?.timing.wakeShift == nil && old.inBedOnly == nil)
        #expect(old.night?.awakeMinutes == record.night?.awakeMinutes && old.night?.score == record.night?.score)
    }

    @Test("Nights from the engine before are calculated again and announced")
    func theHistoryFollowsTheEngine() async throws {
        let demo = DemoHealth(count: 30, now: DayCalculatorTests.now, timeZone: DayCalculatorTests.zone), inputs = DayCalculatorTests.inputs(demo)
        let store = MemoryDayStore(days: demo.days), calculator = DayCalculator(store: store), today = DayCalculatorTests.today
        let fresh = try await calculator.run(from: nil, inputs: inputs)
        let before = DayRun.engines.replacingOccurrences(of: SleepEngine.version, with: "sleep.serena.v1")
        #expect(SleepEngine.version == "sleep.serena.v3" && before != DayRun.engines)

        let records = await store.records(from: today - 29, to: today), memories = await store.memories(from: today - 29, to: today)
        let old = zip(records, memories).map { record, memory in
            var record = record
            record.night?.score.value = 1
            return DayResult(record: record, memory: memory)
        }
        await store.store(old, engines: before)
        #expect(try await calculator.fullRunReason(inputs) == .update)
        // The newest days alone would leave a mix, and that is noticed too.
        _ = try await calculator.run(from: today - 1, inputs: inputs)
        #expect(try await calculator.fullRunReason(inputs) == .update)
        let again = try await calculator.run(from: nil, inputs: inputs)
        #expect(try await calculator.fullRunReason(inputs) == nil)
        #expect(again.records.map(\.night) == fresh.records.map(\.night))
    }

    @Test func theAgeIsTheOneSerenaUses() {
        var person = Person(profile: Profile(birthDay: DayKey(year: 1976, month: 12, day: 24)), startedOn: Self.last)
        let day = DayKey(year: 2026, month: 3, day: 1)
        // Switched off: ranges for all adults.
        #expect(person.sleepSettings(on: day).ageForStageRanges == nil)
        // Switched on years ago. It stays up to date, and the birthday doesn't matter: this year minus the birth year.
        person.sleep.ageForStageRanges = 47
        #expect(person.sleepSettings(on: day).ageForStageRanges == 50)
        #expect(person.sleepSettings(on: DayKey(year: 2027, month: 1, day: 1)).ageForStageRanges == 51)
        person.profile.birthDay = nil
        #expect(person.sleepSettings(on: day).ageForStageRanges == nil)
        #expect(person.sleepSettings(on: day).week == person.sleep.week)
    }
}
