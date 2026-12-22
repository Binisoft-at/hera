import Foundation
import Testing
@testable import HeraCore

/// Serena's file, from the shared folder to the finished day.
@Suite("Serena's nights in the day")
struct SerenaBookTests {
    static let now = DayCalculatorTests.now, zone = DayCalculatorTests.zone
    static var today: DayKey { DayCalculatorTests.today }

    /// A shared folder with Serena's file in it, made up night by night.
    final class Folder {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        private var file: URL { url.appendingPathComponent("Serena/hera/sleep.json") }
        private var writes = 0.0

        init() throws { try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: url) }

        struct Night {
            var day: DayKey
            var score = 77
            var asleep = 420
            var start = "23:30"
            var isDiary = false
            var isBroken = false
        }

        func write(_ nights: [Night], at date: Date = SerenaBookTests.now, zone: TimeZone = SerenaBookTests.zone, version: Int = 1, formula: Int = 1, tonight: Int? = nil) throws {
            let stamp = ISO8601DateFormatter()
            stamp.timeZone = zone
            let list = nights.map { night -> [String: Any] in
                let time = ClockTime(night.start)!, start = time.date(on: time.minutes < 720 ? night.day : night.day - 1, timeZone: zone)
                return ["day": night.isBroken ? "2026-13-40" : night.day.text, "score": night.score, "components": ["duration": night.score, "continuity": night.score, "timing": night.score],
                        "asleepMin": night.asleep, "needMin": 500, "baseNeedMin": 480, "debtMin": 200, "bankMin": -200,
                        "sleepStart": stamp.string(from: start), "sleepEnd": stamp.string(from: start.addingTimeInterval(Double(night.asleep + 10) * 60)), "source": night.isDiary ? "diary" : "health"]
            }
            var all: [String: Any] = ["v": version, "source": "serena", "app": "Serena", "appVersion": "1", "generatedAt": stamp.string(from: date), "timeZone": zone.identifier,
                                      "scoreVersion": formula, "nights": list]
            if let tonight { all["tonight"] = ["day": (DayKey(date, timeZone: zone) + 1).text, "needMin": tonight, "baseNeedMin": 480, "debtMin": 200] }
            try JSONSerialization.data(withJSONObject: all).write(to: file)
            // Two files of one test are written within the same moment.
            writes += 1
            try FileManager.default.setAttributes([.modificationDate: date.addingTimeInterval(writes)], ofItemAtPath: file.path)
        }

        func remove() throws { try FileManager.default.removeItem(at: file) }
    }

    private func world(_ count: Int = 40, now: Date = now) async throws -> (store: MemoryDayStore, calculator: DayCalculator, inputs: CalculationInputs, own: CalculationResult) {
        let demo = DemoHealth(count: count, now: now, timeZone: Self.zone), store = MemoryDayStore(days: demo.days), calculator = DayCalculator(store: store)
        let inputs = DayCalculatorTests.inputs(demo, now: now)
        return (store, calculator, inputs, try await calculator.run(from: nil, inputs: inputs))
    }

    @Test("Serena's numbers win, Recovery counts with them, and without the file everything is as before")
    func winsAndGoes() async throws {
        let (_, calculator, inputs, own) = try await world(), folder = try Folder(), days = [Self.today - 9, Self.today - 1, Self.today]
        // Nobody delivers: nothing is different.
        #expect(try await calculator.readSerena(in: folder.url) == SerenaLook())
        #expect(try await calculator.fullRunReason(inputs) == nil)
        #expect(await calculator.openWork() == nil)
        #expect(try await calculator.run(from: nil, inputs: inputs).records == own.records)

        try folder.write(days.map { .init(day: $0) }, tonight: 515)
        let look = try await calculator.readSerena(in: folder.url)
        #expect(look == SerenaLook(writtenAt: Self.now, changedFrom: days[0], isNewSource: true))
        #expect(try await calculator.fullRunReason(inputs) == .serena)
        #expect(await calculator.openWork()?.from == days[0])
        let hers = try await calculator.run(from: nil, inputs: inputs)
        for record in hers.records {
            let before = try #require(own.records.first { $0.day == record.day })
            guard days.contains(record.day) else {
                // Later nights know the hours of hers, in the debt and in what is usual.
                #expect(record.night?.serena == nil && (record.day > days[0] || record.night == before.night), "\(record.day)")
                continue
            }
            let night = try #require(record.night)
            #expect(night.score.value == 77 && record[.sleepScore] == 77 && record[.timeAsleep] == 420 && record[.sleepNeed] == 500 && night.bank.debtMinutes == 200, "\(record.day)")
            #expect(hers.series[.sleepScore]?[record.day] == 77 && record.recovery.score.drivers.first { $0.id == "sleep" }?.value == 77, "\(record.day)")
            #expect(record.sleepScoreNote == nil && night.stages == before.night?.stages && record.signals == before.signals, "\(record.day)")
            #expect(record.card(.sleep).valueText == MetricID.sleepScore.text(77) && record.card(.sleep).rows.filter(\.isAvailable).allSatisfy { $0.quality == 77 }, "\(record.day)")
        }
        #expect(hers.tonight.bedtime?.need.totalMinutes == 515 && hers.tonight.bedtime?.bank?.debtMinutes == 200)
        #expect(try await calculator.fullRunReason(inputs) == nil)
        #expect(await calculator.openWork() == nil)
        // A second look at the same file.
        #expect(try await calculator.readSerena(in: folder.url) == SerenaLook(writtenAt: Self.now))

        try folder.remove()
        #expect(try await calculator.readSerena(in: folder.url) == SerenaLook(changedFrom: days[0], isNewSource: true))
        #expect(try await calculator.fullRunReason(inputs) == .withoutSerena)
        let again = try await calculator.run(from: nil, inputs: inputs)
        #expect(again.records == own.records && again.series == own.series && again.tonight == own.tonight)
        #expect(try await calculator.fullRunReason(inputs) == nil)
    }

    @Test("Older nights that come later are calculated again too when the file goes")
    func olderNightsLater() async throws {
        let (_, calculator, inputs, own) = try await world(), folder = try Folder()
        for count in [5, 30] {
            try folder.write((0..<count).reversed().map { .init(day: Self.today - $0) })
            let look = try await calculator.readSerena(in: folder.url)
            #expect(look.changedFrom == Self.today - (count - 1))
            _ = try await calculator.run(from: try await calculator.fullRunReason(inputs) == nil ? look.changedFrom : nil, inputs: inputs)
        }
        try folder.remove()
        _ = try await calculator.readSerena(in: folder.url)
        let again = try await calculator.run(from: nil, inputs: inputs)
        #expect(again.records == own.records && again.series == own.series)
    }

    @Test("The page of the connected apps shows what arrives and what doesn't")
    func board() {
        let old = Self.now.addingTimeInterval(-20 * 86_400), problem = ExchangeScan.Problem(app: "serena", file: SerenaFile.name, reason: "Serena ist neuer")
        func serena(_ board: AppsBoard) -> AppsBoard.Row { board.rows.first { $0.app == .serena }! }
        let both = AppsBoard(sources: ["serena": old], problems: [], serena: SerenaLook(writtenAt: Self.now, problem: problem), now: Self.now)
        #expect(serena(both).status == .active && serena(both).lastWrote == Self.now && serena(both).sleepWrote == Self.now)
        #expect(serena(both).problems == [problem] && both.problemCount == 1 && both.connectedCount == 1)
        HeraLanguage.$forced.withValue(true) { #expect(problem.place == "Deine Nächte") }
        // Only her diary comes, no numbers.
        let diary = AppsBoard(sources: ["serena": old], problems: [], serena: SerenaLook(), now: Self.now)
        #expect(serena(diary).status == .quiet && serena(diary).sleepWrote == nil)
        #expect(serena(AppsBoard(sources: [:], problems: [], serena: SerenaLook(), now: Self.now)).status == .neverSeen)
        // The Mac gets the finished nights, not the book.
        #expect(SerenaBook.key.hasPrefix("local."))
    }

    @Test("A night that is too old for the file keeps its number, one that is missing in it goes")
    func window() async throws {
        let store = MemoryDayStore(), calculator = DayCalculator(store: store), folder = try Folder()
        let days = [Self.today - 61, Self.today - 30, Self.today - 5, Self.today]
        try folder.write(days.map { .init(day: $0) })
        _ = try await calculator.readSerena(in: folder.url)
        // Five days later: the oldest is out of reach, the next one can't be read, and one has another score.
        let later = Self.now.addingTimeInterval(5 * 86_400)
        try folder.write([.init(day: days[1], isBroken: true), .init(day: days[2], score: 60), .init(day: days[3])], at: later)
        let broken = try await calculator.readSerena(in: folder.url)
        #expect(broken.problem?.app == "serena" && broken.changedFrom == days[2])
        #expect(await calculator.serenaBook().nights.map(\.day) == days)
        // It is said with every look until it is repaired.
        #expect(try await calculator.readSerena(in: folder.url).problem != nil)

        try folder.write([.init(day: days[2], score: 60), .init(day: days[3])], at: later, formula: 2)
        #expect(try await calculator.readSerena(in: folder.url).changedFrom == days[1])
        let nights = await calculator.serenaBook().nights
        #expect(nights.map(\.day) == [days[0], days[2], days[3]] && nights.map(\.score) == [77, 60, 77] && nights.map(\.formula) == [1, 2, 2])
        // The oldest still has the date it was taken over with.
        #expect(nights.map(\.takenAt) == [Self.now, later, later])
        // The same numbers in a newer file are still from the day they came.
        try folder.write([.init(day: days[2], score: 60), .init(day: days[3])], at: later.addingTimeInterval(86_400), formula: 2)
        let calm = try await calculator.readSerena(in: folder.url)
        #expect(calm.changedFrom == nil && calm.writtenAt == later.addingTimeInterval(86_400))
        #expect(await calculator.serenaBook().nights == nights)
    }

    @Test("A file from a newer Serena changes nothing and is said")
    func newer() async throws {
        let (_, calculator, inputs, _) = try await world(), folder = try Folder()
        try folder.write([.init(day: Self.today)])
        _ = try await calculator.readSerena(in: folder.url)
        let before = try await calculator.run(from: nil, inputs: inputs), book = await calculator.serenaBook()
        try folder.write([], version: 2)
        let look = try await calculator.readSerena(in: folder.url)
        #expect(look.changedFrom == nil && !look.isNewSource && look.writtenAt == Self.now && look.problem?.file == "sleep.json")
        #expect(await calculator.serenaBook() == book)
        #expect(try await calculator.run(from: nil, inputs: inputs).records == before.records)
        // A better version of Hera, or of the file, is read right away.
        try folder.write([.init(day: Self.today, score: 80)])
        #expect(try await calculator.readSerena(in: folder.url).changedFrom == Self.today)
    }

    @Test("Until noon Recovery follows Serena, after that it stands and the page says so", arguments: ["09:30", "15:00"])
    func noon(_ time: String) async throws {
        let now = ClockTime(time)!.date(on: Self.today, timeZone: Self.zone)
        let (store, calculator, inputs, _) = try await world(now: now), folder = try Folder()
        try folder.write([.init(day: Self.today, score: 85)], at: now)
        _ = try await calculator.readSerena(in: folder.url)
        let before = try #require(try await calculator.run(from: nil, inputs: inputs).records.last)
        try folder.write([.init(day: Self.today, score: 45)], at: now)
        let first = try #require(try await calculator.readSerena(in: folder.url).changedFrom)
        #expect(first == Self.today)
        #expect(try await calculator.fullRunReason(inputs) == nil)
        let after = try #require(try await calculator.run(from: first, inputs: inputs).records.last)
        #expect(after.night?.score.value == 45 && after[.sleepScore] == 45)
        if time < "12:00" {
            #expect(after.recovery.score.value != before.recovery.score.value && after.sleepScoreNote == nil)
        } else {
            #expect(after.recovery == before.recovery)
            HeraLanguage.$forced.withValue(true) { #expect(after.sleepScoreNote?.contains("zählt weiter mit 85") == true) }
        }
        #expect(await store.records(from: Self.today, to: Self.today) == [after])
    }

    @Test("Only a diary and no Apple Health: the nights are there, and gone with the file")
    func diaryOnly() async throws {
        let store = MemoryDayStore(), calculator = DayCalculator(store: store), folder = try Folder()
        let inputs = CalculationInputs(person: Person(startedOn: Self.today), now: Self.now, timeZone: Self.zone)
        try folder.write((0..<20).map { .init(day: Self.today - 30 + $0, isDiary: true) })
        _ = try await calculator.readSerena(in: folder.url)
        #expect(try await calculator.fullRunReason(inputs) == .first)
        let result = try await calculator.run(from: nil, inputs: inputs)
        #expect(result.range.lowerBound == Self.today - 30 && result.records.count { $0.night?.score.value == 77 } == 20)
        let night = try #require(result.records.first { $0.day == Self.today - 20 }?.night)
        #expect(night.serena?.isAlone == true && night.serena?.isDiary == true && night.regularity.index != nil)
        // The gap stays a gap.
        #expect(result.records.last?.night == nil && result.series[.sleepScore]?[Self.today] == nil)
        try folder.remove()
        _ = try await calculator.readSerena(in: folder.url)
        let empty = try await calculator.run(from: nil, inputs: inputs)
        #expect(empty.records.allSatisfy { $0.night == nil } && empty.series[.sleepScore] == nil)
        #expect(await store.records(from: Self.today - 40, to: Self.today).allSatisfy { $0.night == nil })
        #expect(await store.cached(SerenaBook.key) == nil)
    }

    @Test("After a flight her file counts all nights with the new clock. Those at home stay as they were")
    func flight() async throws {
        let (_, calculator, inputs, _) = try await world(), folder = try Folder(), tokyo = TimeZone(identifier: "Asia/Tokyo")!
        try folder.write([.init(day: Self.today - 2), .init(day: Self.today - 1)])
        _ = try await calculator.readSerena(in: folder.url)
        // One is missing now, one has moved, and one is new.
        try folder.write([.init(day: Self.today - 1, score: 12, start: "03:00"), .init(day: Self.today, score: 13, start: "03:00")], zone: tokyo)
        #expect(try await calculator.readSerena(in: folder.url).changedFrom == Self.today)
        #expect(await calculator.serenaBook().nights.map(\.score) == [77, 77, 13])
        // Hera spent that night in Vienna, so Serena's day isn't the same day.
        let records = try await calculator.run(from: nil, inputs: inputs).records.suffix(3)
        #expect(records.map { $0.night?.serena == nil } == [false, false, true] && records.last?.night != nil && records.last?.night?.score.value != 13)
        // Another name for the same clock is no other clock.
        try folder.write([.init(day: Self.today - 2), .init(day: Self.today - 1), .init(day: Self.today)], zone: TimeZone(identifier: "Europe/Berlin")!)
        #expect(try await calculator.readSerena(in: folder.url).changedFrom == Self.today)
    }

    @Test("A night abroad and the night the clocks change keep the times on the wall")
    func clocks() throws {
        func records(_ day: DayKey, _ zone: TimeZone) -> [DayKey: DayRecord] {
            // At home until the day before.
            let days = DayKey.range(day - 20, day + 1).map { other in
                let zone = other < day ? Self.zone : zone
                return HealthDay(day: other, timeZoneID: zone.identifier, minuteCount: other.minuteCount(in: zone))
            }
            func night(_ day: DayKey, _ zone: TimeZone) -> SerenaNight {
                let start = ClockTime("23:00")!.date(on: day - 1, timeZone: zone)
                return SerenaNight(day: day, score: 70, parts: ["duration": 70], asleepMinutes: 480, needMinutes: 480, baseNeedMinutes: 480, fellAsleep: start,
                                   wokeUp: start.addingTimeInterval(8 * 3_600), timeZoneID: zone.identifier, takenAt: Self.now)
            }
            let context = DayContext(profile: Profile(), serena: [day - 1: night(day - 1, Self.zone), day: night(day, zone)], startedOn: day - 60,
                                     now: day.start(in: zone).addingTimeInterval(20 * 3_600), timeZone: zone)
            var run = DayRun(range: day - 1...day, slim: days, context: context)
            return Dictionary(uniqueKeysWithValues: run.calculate(to: day, from: days).map { ($0.record.day, $0.record) })
        }
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!, arrival = DayKey(year: 2026, month: 11, day: 8), abroad = records(arrival, tokyo)
        for day in [arrival - 1, arrival] {
            #expect(abroad[day]?[.bedtime] == -60 && abroad[day]?[.wakeTime] == 420 && abroad[day]?.night?.asleepMinutes == 480, "\(day)")
        }
        let night = try #require(abroad[arrival]?.night)
        #expect(ClockTime(night.fellAsleep, timeZone: tokyo).text == "23:00" && ClockTime(night.wokeUp, timeZone: tokyo).text == "07:00" && night.timeZoneID == tokyo.identifier)
        // The Sunday in October has 25 hours, so eight hours of sleep end at six.
        let sunday = DayKey(year: 2026, month: 10, day: 25), home = records(sunday, Self.zone)
        #expect(home[sunday]?[.bedtime] == -60 && home[sunday]?[.wakeTime] == 360 && home[sunday]?.night?.asleepMinutes == 480)
    }
}
