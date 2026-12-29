import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraSleep

/// The person's own page, and what an update may never change for somebody who was here before.
@Suite("Profile")
struct ProfileTests {
    static let zone = TimeZone(identifier: "Europe/Vienna")!
    static let last = DayKey(year: 2026, month: 11, day: 22)

    /// Seventy made-up nights with a watch, over the end of summer time: late ones, broken ones, some missing, a few naps.
    static let days: [HealthDay] = {
        var state: UInt64 = 11
        func random(_ range: ClosedRange<Double>) -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return range.lowerBound + Double(state >> 33) / Double(1 << 31) * (range.upperBound - range.lowerBound)
        }
        return (0..<70).reversed().map { offset in
            let key = last - offset
            var day = HealthDay(day: key, timeZoneID: zone.identifier, minuteCount: key.minuteCount(in: zone))
            day.totals[.exerciseMinutes] = random(0...110).rounded()
            guard offset % 13 != 5 else { return day }
            func record(_ start: Date, _ end: Date, _ stage: SleepStageKind) -> SleepSegmentRecord {
                SleepSegmentRecord(start: start, end: end, stage: stage, sourceID: "com.apple.health.watch", sourceName: "Watch", productType: "Watch7,3")
            }
            var cursor = ClockTime("00:00")!.date(on: key, timeZone: zone).addingTimeInterval((random(-90...75) * 60).rounded())
            let end = cursor.addingTimeInterval((random(5.2...9) * 3_600).rounded())
            while cursor < end {
                let next = min(end, cursor.addingTimeInterval((random(8...55) * 60).rounded()))
                day.sleep.append(record(cursor, next, [.core, .core, .deep, .rem, .core, .awake][Int(random(0...5.99))]))
                cursor = next
            }
            if offset % 9 == 2 {
                let nap = ClockTime("14:00")!.date(on: key, timeZone: zone)
                day.sleep.append(record(nap, nap.addingTimeInterval(random(15...70).rounded() * 60), .unspecified))
            }
            return day
        }
    }()

    static func nights(_ person: Person) -> [SleepNight] {
        let notes = Dictionary(uniqueKeysWithValues: person.sleepNotes.compactMap { day, note in DayKey(day).map { ($0, note) } })
        return SleepEngine.analyse(days: days, notes: notes, profile: person.profile, settings: person.sleepSettings(on: last), timeZone: zone)
            .values.sorted { $0.day < $1.day }
    }

    /// All numbers of all nights, to the last bit, in one.
    static func fingerprint(_ nights: [SleepNight]) -> UInt64 {
        var result: UInt64 = 0xCBF2_9CE4_8422_2325
        for night in nights {
            let numbers = [night.score.value, night.asleepMinutes, night.efficiency, night.latencyMinutes, night.awakeMinutes, Double(night.need.totalMinutes),
                           night.bank.debtMinutes, night.bank.balanceMinutes, night.regularity.index] + SleepDriver.allCases.map(night.quality)
            for number in numbers { result = (result ^ (number?.bitPattern ?? 1)) &* 0x100_0000_01B3 }
        }
        return result
    }

    /// A person as the version before stored one, without a name, health choices or a word about the week.
    static let stored = """
    {"startedOn":"2026-09-01","profile":{"birthDay":"1984-05-17","sex":"male","heightCm":181,"weightKg":78.5,"usesWheelchair":false,"sleepGoalMinutes":465},
     "sleep":{"week":[{"weekday":1,"wake":"06:15","bedtime":"22:15","alarm":true},{"weekday":2,"wake":"06:15","bedtime":"22:15","alarm":true},
       {"weekday":3,"wake":"06:15","bedtime":"22:15","alarm":true},{"weekday":4,"wake":"06:15","bedtime":"22:15","alarm":true},
       {"weekday":5,"wake":"06:15","bedtime":"22:15","alarm":true},{"weekday":6,"wake":"08:00","bedtime":"23:30","alarm":false},
       {"weekday":7,"wake":"08:00","bedtime":"23:30","alarm":false}],
      "oneOffs":[],"workdays":[1,2,3,4,5],"windDownMinutes":45,"sourcePriority":[],"ignoredSources":[],"ageForStageRanges":41},
     "sleepNotes":{},"gramsPerDrink":20}
    """

    @Test("An update changes nobody's nights: the same scores to the last bit") func anOldPersonKeepsTheirScores() throws {
        let person = try JSONDecoder().decode(Person.self, from: Data(Self.stored.utf8))
        #expect(person.sleep.week.first?.wake == ClockTime("06:15") && person.sleep.ageForStageRanges == 41 && person.profile.sleepGoalMinutes == 465)
        #expect(person.name == nil && person.sleep.weekIsSuggested == nil)
        // Taken from the version before anybody could be "new". They only change with a new version of the sleep engine.
        let own = Self.nights(person)
        #expect(own.count == 65 && own.compactMap(\.score.rounded).suffix(12) == [75, 56, 35, 49, 32, 61, 70, 41, 79, 66, 20, 44])
        #expect(Self.fingerprint(own) == 13_083_370_076_664_593_157)
        #expect(Self.fingerprint(Self.nights(Person(startedOn: Self.last))) == 16_260_488_402_191_478_071)
        // A week that was confirmed counts exactly like one that was always there.
        var confirmed = person
        confirmed.sleep.weekIsSuggested = false
        #expect(Self.nights(confirmed) == own && !confirmed.changesHistory(from: person))
    }

    @Test("A new person has no plan, and keeping the suggested week begins to count it") func aNewPerson() {
        let fresh = Person.fresh(on: Self.last)
        var kept = fresh
        kept.sleep.copy(kept.sleep.fullWeek[0], to: [1])
        #expect(kept.sleep.weekIsSuggested == false && kept.sleep.week == fresh.sleep.week && kept.changesHistory(from: fresh))
        var set = fresh
        set.sleep.set(set.sleep.fullWeek[2])
        #expect(set.sleep.weekIsSuggested == false)
        var saved = fresh
        saved.take(kept, since: fresh)
        #expect(saved.sleep.weekIsSuggested == false)
        // The age for the ranges of deep and REM sleep comes with the birthday.
        var born = fresh
        #expect(fresh.sleepSettings(on: Self.last).ageForStageRanges == nil)
        born.profile.birthDay = DayKey(year: 1990, month: 1, day: 1)
        #expect(born.sleepSettings(on: Self.last).ageForStageRanges == 36)
        #expect(Self.nights(fresh).last?.timing.targetBedtime == nil && Self.nights(kept).last?.timing.targetBedtime != nil)
    }

    @Test func names() {
        #expect(Person.cleanName("  Anna \n Maria ") == "Anna Maria" && Person.cleanName("   ") == nil && Person.cleanName("") == nil)
        #expect(Person.cleanName(String(repeating: "a", count: 60))?.count == 40)
        #expect(Person.initials("Anna") == "A" && Person.initials("Anna Maria Berg") == "AB" && Person.initials("jean-luc") == "JL")
        #expect(Person.initials(nil) == nil && Person.initials("  ") == nil && Person.initials("42") == nil && Person.initials("Özil") == "Ö")
    }
}
