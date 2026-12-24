import Foundation
import HeraBase
import Testing
@testable import HeraSleep

@Suite("Entering a night")
struct SleepNoteDraftTests {
    typealias F = SleepFixture
    let later = F.at(F.last + 1, "12:00")
    static let morning = SleepSettings.Morning(weekday: 7, wake: ClockTime("07:30")!, bedtime: ClockTime("23:00")!, alarm: false)

    private func draft(_ day: DayKey = F.last, _ asleep: String = "23:00", _ woke: String = "07:00", out: String? = nil, up: String? = nil,
                       awake: Int = 0) -> SleepNoteDraft {
        var draft = SleepNoteDraft(day: day, note: nil, night: nil, inBed: nil, morning: Self.morning, timeZone: F.vienna)
        draft.fellAsleep = ClockTime(asleep)!
        draft.wokeUp = ClockTime(woke)!
        draft.lightsOut = out.flatMap { ClockTime($0) }
        draft.gotUp = up.flatMap { ClockTime($0) }
        draft.awakeMinutes = awake
        return draft
    }

    @Test func itBeginsWithTheBestThatIsKnown() throws {
        func new(_ note: SleepNote? = nil, inBed: SleepInBed? = nil) -> SleepNoteDraft {
            SleepNoteDraft(day: F.last, note: note, night: nil, inBed: inBed, morning: Self.morning, timeZone: F.vienna)
        }
        let plan = new()
        #expect(plan.mode == .wholeNight && plan.fellAsleep.text == "23:15" && plan.wokeUp.text == "07:30" && plan.asleepMinutes == 495)
        let bed = SleepInBed(start: F.at(F.last - 1, "22:41"), end: F.at(F.last, "06:52"), sourceName: "iPhone")
        #expect(new(inBed: bed).fellAsleep.text == "22:55" && new(inBed: bed).wokeUp.text == "06:52")
        let note = SleepNote(lightsOut: F.at(F.last - 1, "22:40"), fellAsleep: F.at(F.last - 1, "23:05"), wokeUp: F.at(F.last, "06:10"), awakeMinutes: 25)
        #expect(new(note, inBed: bed).note() == note && new(note).awakeMinutes == 25 && new(note).asleepMinutes == 400)
        // Only lights out was known: that is where the sleep began, and it isn't shown twice.
        let short = new(SleepNote(lightsOut: F.at(F.last - 1, "22:40"), wokeUp: F.at(F.last, "06:10")))
        #expect(short.fellAsleep.text == "22:40" && short.lightsOut == nil)
    }

    @Test func theDatesFollowFromTheMorning() throws {
        let over = try #require(draft(out: "22:30", up: "07:20").note())
        #expect(over.fellAsleep == F.at(F.last - 1, "23:00") && over.wokeUp == F.at(F.last, "07:00"))
        #expect(over.lightsOut == F.at(F.last - 1, "22:30") && over.gotUp == F.at(F.last, "07:20") && over.awakeMinutes == nil)
        // After midnight, with the lights out before it.
        let late = try #require(draft(F.last, "00:20", "08:00", out: "23:50").note())
        #expect(late.fellAsleep == F.at(F.last, "00:20") && late.lightsOut == F.at(F.last - 1, "23:50"))
        // Somebody who sleeps by day.
        let day = try #require(draft(F.last, "07:30", "14:30", out: "07:10", up: "14:30").note())
        #expect(day.fellAsleep == F.at(F.last, "07:30") && day.lightsOut == F.at(F.last, "07:10") && day.gotUp == day.wokeUp)
        #expect(draft(F.last, "07:30", "14:30").problem(now: later) == nil && draft(F.last, "07:30", "14:30").asleepMinutes == 420)
    }

    @Test func theClockChangesInBothDirections() {
        // An hour less on 29 March, an hour more on 25 October.
        let spring = DayKey(year: 2026, month: 3, day: 29), autumn = DayKey(year: 2026, month: 10, day: 25)
        #expect(draft(spring).asleepMinutes == 420 && draft(autumn).asleepMinutes == 540)
        #expect(draft(spring).note()?.wokeUp == F.at(spring, "07:00") && draft(autumn).note()?.fellAsleep == F.at(autumn - 1, "23:00"))
    }

    @Test func whatCannotBeSaved() {
        #expect(draft().problem(now: later) == nil)
        #expect(draft(F.last, "06:40", "07:00").problem(now: later) == .tooShort && draft(F.last, "06:30", "07:00").problem(now: later) == nil)
        #expect(draft(F.last, "14:55", "07:00").problem(now: later) == .tooLong && draft(F.last, "15:00", "07:00").problem(now: later) == nil)
        #expect(draft(F.last, "07:00", "07:00").problem(now: later) == .tooLong)
        #expect(draft(awake: 240).problem(now: later) == nil && draft(F.last, "00:00", "07:00", awake: 215).problem(now: later) == .tooMuchAwake)
        #expect(draft(out: "20:00").problem(now: later) == nil && draft(out: "19:55").problem(now: later) == .farFromRecording)
        #expect(draft(up: "10:00").problem(now: later) == nil && draft(up: "10:05").problem(now: later) == .farFromRecording)
        #expect(draft(up: "06:55").problem(now: later) == .farFromRecording)
        #expect(draft().problem(now: F.at(F.last, "06:59")) == .inFuture && draft().problem(now: F.at(F.last, "07:00")) == nil)
        #expect(draft(up: "07:30").problem(now: F.at(F.last, "07:15")) == .inFuture)
        #expect(draft(F.last, "13:00", "14:10").problem(now: later) == .nap && draft(F.last, "11:00", "14:00").problem(now: later) == nil)
    }

    @Test func aroundARecordingOnlyTheEdgesCount() throws {
        let records = F.night(F.last), start = records[0].start, end = records[records.count - 1].end
        let night = try #require(SleepEngine.analyse(days: F.days(records), profile: Profile(), timeZone: F.vienna)[F.last])
        var draft = SleepNoteDraft(day: F.last, note: nil, night: night, inBed: nil, morning: Self.morning, timeZone: F.vienna)
        #expect(draft.mode == .aroundRecording && draft.note() == nil && draft.asleepMinutes == 450 && draft.problem(now: later) == nil)
        draft.lightsOut = ClockTime(start.addingTimeInterval(-25 * 60), timeZone: F.vienna)
        draft.gotUp = ClockTime(end, timeZone: F.vienna)
        let note = try #require(draft.note())
        #expect(note == SleepNote(lightsOut: start.addingTimeInterval(-25 * 60), gotUp: end))
        let again = try #require(SleepEngine.analyse(days: F.days(records), notes: [F.last: note], profile: Profile(), timeZone: F.vienna)[F.last])
        #expect(again.latencyMinutes == 25 && again.usesNote && again.asleepMinutes == 450)
        draft.lightsOut = ClockTime(start.addingTimeInterval(-181 * 60), timeZone: F.vienna)
        #expect(draft.problem(now: later) == .farFromRecording)
    }

    /// Recorded sleep ends at some second, and nobody enters seconds.
    @Test func gettingUpInTheMinuteOfWakingUp() throws {
        let start = F.at(F.last - 1, "23:00").addingTimeInterval(20), end = F.at(F.last, "06:30").addingTimeInterval(41)
        let days = F.days([F.record(start, end, .core)])
        let night = try #require(SleepEngine.analyse(days: days, profile: Profile(), timeZone: F.vienna)[F.last])
        var draft = SleepNoteDraft(day: F.last, note: nil, night: night, inBed: nil, morning: Self.morning, timeZone: F.vienna)
        draft.gotUp = ClockTime("06:30")
        draft.lightsOut = ClockTime("23:00")
        #expect(draft.problem(now: later) == nil && draft.note()?.gotUp == end && draft.note()?.lightsOut == F.at(F.last - 1, "23:00"))
    }

    // MARK: What becomes of it

    @Test func anEnteredNightIsARealOne() throws {
        let notes = Dictionary(uniqueKeysWithValues: (0..<5).map { (F.last - $0, draft(F.last - $0, awake: 20).note()!) })
        let night = try #require(SleepEngine.analyse(days: [], notes: notes, profile: Profile(), timeZone: F.vienna)[F.last])
        #expect(night.score.value != nil && night.score.confidence == .low && night.asleepMinutes == 460 && night.stages == nil)
        #expect(night.need.totalMinutes > 0 && night.bank.nights.count == 5 && night.sourceName == nil && night.awakeMinutes == 20)
    }

    @Test func sleepAfterANightShiftIsTheNight() throws {
        let note = try #require(draft(F.last, "07:30", "14:30").note())
        // The watch took part of it for a nap. Counted once, it is the night.
        let nap = F.record(F.at(F.last, "12:30"), F.at(F.last, "14:20"), .unspecified)
        let days = F.days([nap])
        let night = try #require(SleepEngine.analyse(days: days, notes: [F.last: note], profile: Profile(), timeZone: F.vienna)[F.last])
        #expect(night.asleepMinutes == 420 && night.score.value != nil)
        let next = try #require(SleepEngine.analyse(days: days, notes: [F.last: note, F.last + 1: draft(F.last + 1).note()!], profile: Profile(),
                                                    timeZone: F.vienna)[F.last + 1])
        #expect(next.napsBefore.isEmpty && next.bank.nights.count == 2 && next.bank.nights.first?.sleptMinutes == 420)
    }
}
