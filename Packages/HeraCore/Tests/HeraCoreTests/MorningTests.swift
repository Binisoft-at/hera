import Foundation
import Testing
@testable import HeraCore
import HeraBase
@testable import HeraSleep

/// Noticing that somebody is up, and saying it once.
@Suite("The morning after the night")
struct MorningTests {
    static let zone = DayRunTests.zone
    static let today = DayRunTests.today
    typealias Awake = WakeState.Awake

    static func at(_ time: String, _ day: DayKey = today) -> Date { ClockTime(time)!.date(on: day, timeZone: zone) }

    /// A night from the demo that ends when the test wants it to. Need and stages stay.
    static func record(until end: String = "06:48", asleep: Double = 440) -> DayRecord {
        var record = DayRunTests.all.last!.record
        record.workouts = []
        record.night?.wokeUp = at(end)
        record.night?.fellAsleep = at(end).addingTimeInterval(-(asleep + 15) * 60)
        record.night?.asleepMinutes = asleep
        return record
    }

    /// `steps`: minute of the day to number of steps.
    static func health(_ steps: [(String, Double)] = []) -> HealthDay {
        var day = HealthDay(day: today, timeZoneID: zone.identifier)
        for (time, count) in steps { day.steps[ClockTime(time)!.minutes] = count }
        return day
    }

    static func state(until end: String = "06:48", asleep: Double = 440, now: String, usual: String? = "07:00", steps: [(String, Double)] = [], opened: String? = nil,
                      phone: Bool = false, serena: SerenaWake? = nil) -> WakeState {
        WakeState(record(until: end, asleep: asleep), health: health(steps),
                  signs: WakeSigns(now: at(now), openedAt: opened.map { at($0) }, isPhoneInUse: phone, serena: serena, usualWake: usual.flatMap(ClockTime.init)))
    }

    static func awake(_ end: String, tellAt: String, _ sign: WakeSign) -> WakeState { .awake(Awake(since: at(end), tellAt: at(tellAt), sign: sign)) }

    // MARK: Is the night over?

    @Test("A few minutes after the first sign of being up")
    func signs() {
        #expect(Self.state(now: "06:50", steps: [("06:49", 20), ("06:50", 25)]) == Self.awake("06:48", tellAt: "06:53", .steps))
        #expect(Self.state(now: "06:50", phone: true) == Self.awake("06:48", tellAt: "06:53", .phone))
        #expect(Self.state(now: "06:51", opened: "06:50", phone: true) == Self.awake("06:48", tellAt: "06:53", .opened))
        // The data has come late: at once.
        #expect(Self.state(now: "07:20", phone: true) == Self.awake("06:48", tellAt: "07:20", .phone))
        // Turning over isn't walking, and what was before the end of the night doesn't count.
        #expect(Self.state(now: "06:55", steps: [("06:30", 80), ("06:48", 40), ("06:52", 12)]) == Self.awake("06:48", tellAt: "07:08", .time))
        #expect(Self.state(now: "06:55", opened: "06:20") == Self.awake("06:48", tellAt: "07:08", .time))
    }

    @Test("In the middle of the night nobody is up")
    func middleOfTheNight() {
        // To the bathroom at five to four, with a look at the phone.
        #expect(Self.state(until: "03:55", asleep: 290, now: "04:05", steps: [("03:57", 40), ("04:02", 40)], opened: "04:00", phone: true) == .asleep)
        #expect(Self.state(until: "05:10", asleep: 330, now: "05:20", steps: [("05:12", 60)], phone: true) == .asleep)
        // Nothing before four, even with everything speaking for it.
        #expect(Self.state(until: "02:00", asleep: 400, now: "03:50", steps: [("02:30", 500), ("03:45", 500)], phone: true) == .asleep)
        // No night yet, or one that hasn't ended.
        #expect(Self.state(until: "07:30", now: "07:00") == .noNight)
        var none = Self.record()
        none.night = nil
        #expect(WakeState(none, health: nil, signs: WakeSigns(now: Self.at("08:00"), isPhoneInUse: true)) == .noNight)
    }

    @Test("Up much earlier than usual needs clear signs")
    func early() {
        let short = 300.0
        // Up and about for twenty minutes.
        let walking: [(String, Double)] = [("05:05", 90), ("05:12", 90), ("05:20", 60)]
        #expect(Self.state(until: "05:00", asleep: short, now: "05:15", steps: walking) == .asleep)
        #expect(Self.state(until: "05:00", asleep: short, now: "05:22", steps: walking) == Self.awake("05:00", tellAt: "05:22", .steps))
        // Walked, but that was a while ago: probably back in bed.
        #expect(Self.state(until: "05:00", asleep: short, now: "05:40", steps: walking) == .asleep)
        // Slept enough: two hours early is still the morning.
        #expect(Self.state(until: "05:15", asleep: 480, now: "05:18", phone: true) == Self.awake("05:15", tellAt: "05:20", .phone))
        // Awake for an hour and a half and reading.
        #expect(Self.state(until: "04:40", asleep: short, now: "06:12", phone: true) == Self.awake("04:40", tellAt: "06:12", .phone))
        // Long awake without any sign: the watch may just have been taken off.
        #expect(Self.state(until: "04:40", asleep: short, now: "06:12") == .asleep)
        var run = Self.record(until: "05:00", asleep: short)
        run.workouts = [WorkoutRecord(kind: .running, start: Self.at("05:12"), end: Self.at("05:40"))]
        let signs = WakeSigns(now: Self.at("05:41"), usualWake: ClockTime("07:00"))
        #expect(WakeState(run, health: nil, signs: signs) == Self.awake("05:00", tellAt: "05:41", .workout))
    }

    @Test("Without a usual time, six o'clock counts as the morning")
    func unknownHabit() {
        #expect(Self.state(until: "05:30", asleep: 330, now: "05:40", usual: nil, phone: true) == Self.awake("05:30", tellAt: "05:40", .phone))
        #expect(Self.state(until: "04:50", asleep: 300, now: "05:00", usual: nil, phone: true) == .asleep)
    }

    // MARK: Serena's alarm

    @Test("Stopping Serena's alarm is the clearest sign")
    func alarm() {
        let stopped = SerenaWake(day: Self.today, awakeAt: Self.at("05:30"), isAlarm: true)
        #expect(Self.state(until: "05:28", asleep: 300, now: "05:31", serena: stopped) == Self.awake("05:28", tellAt: "05:35", .alarm))
        // The last part of the night is still on its way.
        #expect(Self.state(until: "03:10", asleep: 200, now: "05:31", serena: stopped) == Self.awake("03:10", tellAt: "05:50", .alarm))
        // Dozed for ten minutes more.
        #expect(Self.state(until: "05:41", asleep: 310, now: "05:42", serena: stopped) == Self.awake("05:41", tellAt: "05:42", .alarm))
        // Fell asleep again: the alarm says nothing any more.
        #expect(Self.state(until: "06:40", asleep: 370, now: "06:42", phone: true, serena: stopped) == Self.awake("06:40", tellAt: "06:45", .phone))
        // Yesterday's file.
        var old = stopped
        old.day = Self.today - 1
        #expect(Self.state(until: "05:28", asleep: 300, now: "05:31", serena: old) == .asleep)
        #expect(Self.state(now: "06:50", serena: SerenaWake(day: Self.today, awakeAt: Self.at("06:49"))) == Self.awake("06:48", tellAt: "06:54", .serena))
    }

    @Test("Before an alarm that is still to ring, nobody is taken for up without clear signs")
    func alarmAhead() {
        let waiting = SerenaWake(day: Self.today, nextAlarm: Self.at("07:15"))
        #expect(Self.state(now: "06:55", phone: true, serena: waiting) == .asleep)
        #expect(Self.state(now: "07:10", steps: [("06:55", 120), ("07:08", 120)], serena: waiting) == Self.awake("06:48", tellAt: "07:10", .steps))
        // Once it has rung, the morning is the morning. And an alarm for tomorrow doesn't matter.
        #expect(Self.state(until: "07:14", now: "07:16", phone: true, serena: waiting) == Self.awake("07:14", tellAt: "07:19", .phone))
        #expect(Self.state(now: "06:50", phone: true, serena: SerenaWake(day: Self.today, nextAlarm: Self.at("06:45", Self.today + 1))) == Self.awake("06:48", tellAt: "06:53", .phone))
    }

    @Test("Serena's file is read, and a broken one is no file")
    func file() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), file = folder.appendingPathComponent("Serena/hera/wake.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(SerenaWake.read(in: folder) == nil)
        try Data(#"{"v":1,"source":"serena","day":"2026-12-10","awakeAt":"2026-12-10T06:49:00+01:00","by":"alarmWatch","writtenAt":"2026-12-10T06:49:03+01:00","nextAlarm":"2026-12-11T06:45:00+01:00","new":[1]}"#.utf8).write(to: file)
        #expect(SerenaWake.read(in: folder) == SerenaWake(day: Self.today, awakeAt: Self.at("06:49"), isAlarm: true, nextAlarm: Self.at("06:45", Self.today + 1)))
        func read(_ text: String) -> SerenaWake? { SerenaWake.read(Data(text.utf8)) }
        // Byte for byte the file from Serena's own tests (docs/HERA.md in her repository).
        let hers = try #require(read(#"{"awakeAt":"2026-12-23T06:49:00+01:00","by":"alarmWatch","day":"2026-12-23","nextAlarm":"2026-12-24T06:45:00+01:00","source":"serena","v":1,"writtenAt":"2026-12-23T06:49:02+01:00"}"#))
        let day = try #require(DayKey("2026-12-23"))
        #expect(hers == SerenaWake(day: day, awakeAt: Self.at("06:49", day), isAlarm: true, nextAlarm: Self.at("06:45", day + 1)))
        #expect(read(#"{"v":1,"source":"serena","day":"2026-12-10"}"#) == SerenaWake(day: Self.today))
        #expect(read(#"{"v":1,"source":"serena","day":"2026-12-10","awakeAt":"soon","by":"opened"}"#) == SerenaWake(day: Self.today))
        for broken in ["", "[]", #"{"v":2,"source":"serena","day":"2026-12-10"}"#, #"{"v":1,"source":"nina","day":"2026-12-10"}"#, #"{"v":1,"source":"serena","day":"2026-13-10"}"#] {
            #expect(read(broken) == nil, "\(broken)")
        }
    }

    // MARK: Habits

    @Test("Workdays and weekends have their own time to wake up")
    func habit() {
        // 10 December 2026 is a Thursday.
        let times = MetricSeries(Dictionary(uniqueKeysWithValues: (1...28).map { back in
            let day = Self.today - back
            return (day, day.isWeekend ? 540 : 400 + Double(back % 3))
        }))
        #expect(WakeHabit.usual(times, on: Self.today) == ClockTime(minutes: 401))
        #expect(WakeHabit.usual(times, on: Self.today + 2) == ClockTime(minutes: 540))
        #expect(WakeHabit.usual(MetricSeries([Self.today - 1: 400, Self.today - 2: 410]), on: Self.today) == nil)
        func look(_ now: String, _ day: DayKey = Self.today, alarm: Date? = nil) -> Date { WakeHabit.nextLook(times, alarm: alarm, now: Self.at(now, day), timeZone: Self.zone) }
        #expect(look("22:30", Self.today - 1) == Self.at("06:46"))
        #expect(look("02:00") == Self.at("06:46"))
        #expect(look("22:30", Self.today - 1, alarm: Self.at("05:30")) == Self.at("05:35"))
        // During the day every hour is as good as another.
        #expect(look("12:00") == Self.at("13:00"))
        #expect(WakeHabit.nextLook(MetricSeries(), now: Self.at("23:00"), timeZone: Self.zone) == Self.at("23:00").addingTimeInterval(3_600))
        // The iPhone was still locked: soon again, but not the whole day.
        func missing(_ now: String) -> Date { WakeHabit.nextLook(times, isNightKnown: false, now: Self.at(now), timeZone: Self.zone) }
        #expect(missing("06:50") == Self.at("07:05") && missing("11:00") == Self.at("12:00") && missing("02:00") == Self.at("06:46"))
    }

    // MARK: One message

    @Test("One message a morning, and corrections without a sound")
    func once() {
        let up = Self.awake("06:48", tellAt: "06:53", .phone)
        func next(_ state: WakeState, _ memory: MorningMemory?, _ now: String) -> (step: MorningStep, memory: MorningMemory) {
            MorningStep.next(state, on: Self.today, memory: memory, shownFor: nil, now: Self.at(now))
        }
        let planned = next(up, MorningMemory(day: Self.today - 1, tellAt: Self.at("06:50", Self.today - 1), isSeen: true), "06:49")
        #expect(planned.step == .tell(at: Self.at("06:53"), isQuiet: false))
        #expect(planned.memory == MorningMemory(day: Self.today, tellAt: Self.at("06:53"), sign: .phone))
        // Fallen asleep again before it came: it waits.
        let back = next(.asleep, planned.memory, "06:51")
        #expect(back.step == .withdraw && back.memory == MorningMemory(day: Self.today))
        #expect(next(.asleep, back.memory, "06:52").step == .nothing)
        // It has come. New numbers only change it.
        #expect(next(up, planned.memory, "06:54").step == .correct)
        #expect(next(up, planned.memory, "06:54").memory == planned.memory)
        #expect(next(.asleep, planned.memory, "06:54").step == .nothing)
        #expect(next(Self.awake("08:10", tellAt: "08:15", .steps), planned.memory, "08:11").step == .correct)
        // Late data: at once. Without a sign of being up: without a sound.
        #expect(next(Self.awake("06:48", tellAt: "07:20", .time), nil, "07:20").step == .tell(at: nil, isQuiet: true))
        // Hours later it helps nobody.
        #expect(next(Self.awake("06:48", tellAt: "12:20", .phone), nil, "12:20").step == .nothing)
    }

    @Test("Whoever has seen the night in Hera gets no message about it")
    func seen() {
        let up = Self.awake("06:48", tellAt: "06:53", .opened), now = Self.at("06:50")
        func next(_ state: WakeState, _ memory: MorningMemory?, shownFor: TimeInterval?) -> (step: MorningStep, memory: MorningMemory) {
            MorningStep.next(state, on: Self.today, memory: memory, shownFor: shownFor, now: now)
        }
        // Hera was still open from the evening: only a glance, so the message is planned all the same.
        let glance = next(Self.awake("06:40", tellAt: "06:50", .phone), nil, shownFor: 0)
        #expect(glance.step == .tell(at: Self.at("06:51"), isQuiet: false) && !glance.memory.isSeen)
        let seen = next(up, glance.memory, shownFor: 21)
        #expect(seen.step == .withdraw && seen.memory.isSeen)
        #expect(next(up, nil, shownFor: 21).step == .nothing)
        #expect(MorningStep.next(up, on: Self.today, memory: seen.memory, shownFor: nil, now: Self.at("06:58")).step == .nothing)
        // Opening Hera at night is no look at the night.
        #expect(!next(.asleep, nil, shownFor: 60).memory.isSeen)
    }

    @Test("Serena learns who speaks about the night")
    func forSerena() throws {
        let now = Self.at("07:00"), told = MorningMemory(day: Self.today, tellAt: Self.at("06:53"), sign: .phone)
        let file = MorningFile(sends: true, memory: told, now: now, timeZone: Self.zone)
        #expect(String(decoding: try file.data(), as: UTF8.self)
            == #"{"sends":true,"sentAt":"2026-12-10T06:53:00+01:00","sentDay":"2026-12-10","source":"hera","v":1,"writtenAt":"2026-12-10T07:00:00+01:00"}"#)
        #expect(try JSONDecoder().decode(MorningFile.self, from: file.data()) == file)
        // Not before it was really sent.
        #expect(MorningFile(sends: true, memory: told, now: Self.at("06:50"), timeZone: Self.zone).sentDay == nil)
        #expect(file.isWorthWriting(over: nil))
        #expect(!MorningFile(sends: true, memory: told, now: Self.at("09:00"), timeZone: Self.zone).isWorthWriting(over: file))
        #expect(MorningFile(sends: false, memory: told, now: now, timeZone: Self.zone).isWorthWriting(over: file))
        #expect(MorningFile(sends: true, memory: told, now: Self.at("09:00", Self.today + 1), timeZone: Self.zone).isWorthWriting(over: file))
    }

    // MARK: Its words

    @Test("The message has the numbers of the pages")
    func words() throws {
        let record = Self.record(), night = try #require(record.night)
        for german in [true, false] {
            try HeraLanguage.$forced.withValue(german) {
                let message = try #require(MorningMessage(record))
                #expect(message.title.contains(record.card(.sleep).valueText) && message.title.contains(record.card(.recovery).valueText))
                #expect(message.subtitle.contains(HeraFormat.duration(minutes: night.asleepMinutes)))
                #expect(message.body.contains("06:48") && message.body.contains("HRV") && message.body.contains(MetricID.sleepBank.text(record[.sleepBank])))
                #expect(!(message.title + message.subtitle + message.body).contains("–"), "Nothing missing is shown")
                #expect(message.body.split(separator: "\n").count <= 5)
                let small = try #require(MorningMessage(record, parts: []))
                #expect(!small.title.contains(MetricID.recovery.title) && !small.body.contains("\n") && small.body.contains("06:48"))
                let all = try #require(MorningMessage(record, parts: Set(MorningPart.allCases)))
                #expect(all.body.count > message.body.count)
            }
        }
        var none = record
        none.night = nil
        #expect(MorningMessage(none) == nil)
    }

    @Test("What wasn't measured is left out, and a sick day has no target")
    func missing() throws {
        try HeraLanguage.$forced.withValue(true) {
            var record = Self.record()
            record.tiles = []
            record.night?.stages = nil
            record.values[.sleepBank] = nil
            record.target.mode = .sick
            record.recovery.score = .missing(.recovery, .notEnoughHistory, engine: "test")
            let message = try #require(MorningMessage(record))
            #expect(message.title == "Schlaf " + record.card(.sleep).valueText)
            #expect(message.body == "23:13\u{00A0}bis\u{00A0}06:48")
        }
    }

    @Test("A line breaks between two values, never inside one")
    func breaks() throws {
        try HeraLanguage.$forced.withValue(true) {
            let lines = try #require(MorningMessage(Self.record())).body.split(separator: "\n").map(String.init)
            #expect(lines[0].split(separator: " ").count == 3 && lines[0].split(separator: " ")[1].hasPrefix("tief"))
            #expect(lines[1].split(separator: " ").count == 2 && lines[1].split(separator: " ")[1].hasPrefix("Puls"))
            #expect(lines.allSatisfy { $0.count <= 42 }, "\(lines)")
        }
    }
}
