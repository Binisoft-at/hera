import Foundation
import HeraBase
import Testing
@testable import HeraSleep

@Suite("A week nobody has set yet")
struct LearnedWeekTests {
    typealias F = SleepFixture
    /// A Monday.
    static let today = DayKey(year: 2026, month: 11, day: 23)

    private func night(_ daysAgo: Int, _ asleep: String, _ woke: String) -> SleepSettings.KnownNight {
        .init(day: Self.today - daysAgo, fellAsleep: ClockTime(asleep)!.minutes, wokeUp: ClockTime(woke)!.minutes)
    }

    private func learned(_ nights: [SleepSettings.KnownNight], workdays: Set<Int> = [1, 2, 3, 4, 5]) -> [SleepSettings.Morning] {
        SleepSettings.learnedWeek(nights, workdays: workdays, before: Self.today)
    }

    @Test func mediansAroundMidnight() {
        // Tuesday to Thursday, and one weekend, which isn't enough.
        let week = learned([night(6, "23:50", "07:02"), night(5, "00:10", "07:10"), night(4, "00:30", "08:40"), night(2, "03:00", "11:00"), night(1, "03:00", "11:00")])
        #expect(week.map(\.weekday) == Array(1...7) && Set(week.prefix(5).map(\.bedtime.text)) == ["23:55"] && Set(week.prefix(5).map(\.wake.text)) == ["07:10"])
        #expect(Array(week.suffix(2)) == Array(SleepSettings.defaultWeek.suffix(2)))
        #expect(week.map(\.alarm) == SleepSettings.defaultWeek.map(\.alarm))
        // Minutes before midnight can also come as negative numbers, as the history keeps them.
        let signed = learned([.init(day: Self.today - 6, fellAsleep: -10, wokeUp: 422), night(5, "00:10", "07:10"), night(4, "00:30", "08:40")])
        #expect(signed == week)
    }

    @Test func tooLittleOrTooOld() {
        #expect(learned([]) == SleepSettings.defaultWeek)
        #expect(learned([night(5, "01:00", "09:00"), night(4, "01:00", "09:00")]) == SleepSettings.defaultWeek)
        #expect(learned((26...40).map { night($0, "01:00", "09:00") }) != SleepSettings.defaultWeek)
        #expect(learned((29...50).map { night($0, "01:00", "09:00") }) == SleepSettings.defaultWeek)
        #expect(learned((-3...0).map { night($0, "01:00", "09:00") }) == SleepSettings.defaultWeek)
    }

    @Test func freeDaysAndShifts() {
        let nights = (1...28).map { ago -> SleepSettings.KnownNight in
            (Self.today - ago).isWeekend ? night(ago, "01:15", "09:20") : night(ago, "08:15", "14:45")
        }
        let week = learned(nights)
        #expect(week[0].bedtime.text == "08:00" && week[0].wake.text == "14:45" && week[6].bedtime.text == "01:00" && week[6].wake.text == "09:20")
        // Somebody who works on weekends.
        let other = learned(nights, workdays: [6, 7])
        #expect(other[5].wake.text == "09:20" && other[2].wake.text == "14:45")
        // Every six hours another time: any answer is fine, it just has to be one.
        #expect(learned([night(6, "00:00", "06:00"), night(5, "06:00", "12:00"), night(4, "12:00", "18:00"), night(3, "18:00", "00:00")]).count == 7)
    }

    /// Going to bed at one every night is a steady rhythm. Only a plan can make it late, and there is none.
    @Test func ownTimesCostNothingWithoutAPlan() throws {
        let records = (0..<20).flatMap { F.night(F.last - $0, wake: "09:00", asleep: 7.75, awake: 15) }
        func nights(_ suggested: Bool?) -> [DayKey: SleepNight] {
            var settings = SleepSettings()
            settings.weekIsSuggested = suggested
            return SleepEngine.analyse(days: F.days(records), profile: Profile(), settings: settings, timeZone: F.vienna)
        }
        let free = try #require(nights(true)[F.last]), planned = try #require(nights(nil)[F.last])
        #expect(free.timing.targetBedtime == nil && free.timing.late == nil && free.quality(.timing) == 100 && free.score.state == .ready)
        #expect((planned.quality(.timing) ?? 100) < 100 && planned.timing.late ?? 0 > 60 && nights(false) == nights(nil))
        // The first night has nothing to compare with: the part is left out, and nothing is claimed about a plan.
        let first = try #require(nights(true)[F.last - 19])
        #expect(first.quality(.timing) == nil && first.score.value != nil)
        #expect(first.text(for: .timing).explanation == "Your usual time is known after three nights.")
        #expect(nights(nil)[F.last - 19]?.text(for: .timing).explanation.contains("planned") == true)
    }

    @Test func tonightFollowsTheNights() throws {
        let records = (0..<20).flatMap { F.night(F.last - $0, wake: "09:00", asleep: 7.75, awake: 15) }
        func plan(_ suggested: Bool?) throws -> BedtimePlan {
            var settings = SleepSettings()
            settings.weekIsSuggested = suggested
            return try #require(SleepEngine.tonight(days: F.days(records), profile: Profile(), settings: settings, now: F.at(F.last, "20:00"), timeZone: F.vienna))
        }
        let own = try plan(nil), learned = try plan(true)
        #expect(ClockTime(learned.wake, timeZone: F.vienna).text == "09:00" && learned.need == own.need && learned.hasAlarm == own.hasAlarm)
        #expect(own.wake == SleepSettings.defaultWeek[0].wake.date(on: F.last + 1, timeZone: F.vienna))
        #expect(try plan(false) == own)
    }

    @Test func anOlderNightStillReads() throws {
        let night = try #require(SleepEngine.analyse(days: F.days(F.nights(5)), profile: Profile(), timeZone: F.vienna)[F.last])
        let stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(night.timing)) as? [String: Any])
        #expect(stored["targetBedtime"] as? Int == night.timing.targetBedtime)
        var settings = SleepSettings()
        settings.weekIsSuggested = true
        let free = try #require(SleepEngine.analyse(days: F.days(F.nights(5)), profile: Profile(), settings: settings, timeZone: F.vienna)[F.last])
        #expect(try JSONDecoder().decode(SleepNight.self, from: JSONEncoder().encode(free)) == free)
    }

    @Test func lightsOutCanBeAddedByPeopleWithoutSerena() throws {
        let night = try #require(SleepEngine.analyse(days: F.days(F.nights(2)), profile: Profile(), timeZone: F.vienna)[F.last])
        HeraLanguage.$forced.withValue(true) {
            SiblingApps.$forced.withValue([]) { #expect(night.text(for: .latency).explanation.hasSuffix("Du kannst es auf dieser Seite ergänzen.")) }
            SiblingApps.$forced.withValue([.serena]) { #expect(night.text(for: .latency).explanation.hasPrefix("Deine Uhr merkt sich nicht")) }
        }
    }
}
