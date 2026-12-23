import Foundation
import Testing
@testable import HeraCore

/// Whole days through all engines, with the made-up person of the demo mode.
@Suite("Day results")
struct DayRunTests {
    static let zone = TimeZone(identifier: "Europe/Vienna")!
    static let now = ISO8601DateFormatter().date(from: "2026-12-10T16:40:00+01:00")!
    static let demo = DemoHealth(count: 170, now: now, timeZone: zone)
    static let today = DayKey(now, timeZone: zone)
    static let context = DayContext(profile: DemoHealth.profile, strength: demo.strength, startedOn: today - 60, now: now, timeZone: zone)

    /// Everything in stretches of 14 days, as the app does it.
    static func run(_ range: ClosedRange<DayKey>, memories: [DayMemory] = [], context: DayContext = context,
                    stretch: Int = 14) -> [(record: DayRecord, memory: DayMemory)] {
        let slim = demo.days.filter { $0.day >= range.lowerBound - DayRun.slimDaysBefore && $0.day <= range.upperBound + 1 }.map(\.slim)
        var run = DayRun(range: range, slim: slim, memories: memories, context: context)
        var result: [(record: DayRecord, memory: DayMemory)] = []
        var first = range.lowerBound
        while first <= range.upperBound {
            let last = min(range.upperBound, first + (stretch - 1))
            result += run.calculate(to: last, from: demo.days.filter { $0.day >= first - 2 && $0.day <= last + 1 })
            first = last + 1
        }
        return result
    }

    static let all = run(today - 140...today)

    @Test func everyScoreHasANumberAfterTheFirstWeeks() {
        let settled = Self.all.map(\.record).suffix(80)
        for record in settled {
            for kind in [ScoreKind.strain, .recovery, .sleep, .stress, .energy] {
                let result = record.result(kind)
                #expect(result.value.map { (0...100).contains($0) } ?? false, "\(kind) on \(record.day.text): \(result.state)")
            }
        }
        #expect(settled.count { $0.nutrition.score.value != nil } > 60)
        #expect(settled.allSatisfy { !$0.tiles.isEmpty })
    }

    @Test func scoresSpreadOverTheScale() {
        let settled = Self.all.map(\.record).suffix(100).dropLast()
        for kind in ScoreKind.allCases {
            let values = settled.compactMap { $0.result(kind).value }
            let low = values.min() ?? 0, high = values.max() ?? 0
            #expect(high - low > 12, "\(kind) only runs from \(low) to \(high)")
        }
        // A cold two weeks ago has to show.
        let recovery = { (day: DayKey) in Self.all.first { $0.record.day == day }?.record.recovery.score.value ?? .nan }
        #expect(recovery(Self.today - 14) < recovery(Self.today - 25) - 15)
    }

    /// The three newest days, calculated from memory, are the same as in the full run.
    @Test func newDaysMatchTheFullHistory() {
        let start = Self.today - 2
        let short = Self.run(start...Self.today, memories: Self.all.map(\.memory).filter { $0.day < start }, stretch: 3)
        let full = Self.all.suffix(3)
        #expect(short.count == 3)
        for (a, b) in zip(short, full) {
            for (metric, value) in b.record.values {
                #expect(abs((a.record.values[metric] ?? .infinity) - value) < 1e-9, "\(metric) on \(a.record.day.text)")
            }
            #expect(a.record == b.record)
            #expect(a.memory == b.memory)
        }
    }

    @Test func theLengthOfAStretchDoesNotMatter() {
        let range = Self.today - 30...Self.today
        let a = Self.run(range, stretch: 1), b = Self.run(range, stretch: 31)
        #expect(a.map(\.record) == b.map(\.record))
    }

    @Test func recordsSurviveStorage() throws {
        let last = try #require(Self.all.last)
        let record = try JSONEncoder().encode(last.record), memory = try JSONEncoder().encode(last.memory)
        #expect(try JSONDecoder().decode(DayMemory.self, from: memory) == last.memory)
        let read = try JSONDecoder().decode(DayRecord.self, from: record)
        #expect(read.values == last.record.values && read.strain == last.record.strain)
        #expect(record.count < 90_000, "\(record.count) bytes")
        #expect(memory.count < 6_000, "\(memory.count) bytes")
    }

    @Test func todayIsNeverFinal() throws {
        let today = try #require(Self.all.last?.record)
        #expect(today.strain.score.state != .ready)
        #expect(today.nutrition.score.state != .ready)
        #expect(!today.strain.isFinal)
        let yesterday = try #require(Self.all.dropLast().last?.record)
        #expect(yesterday.nutrition.isOver)
        // The watch may deliver late data for two days.
        #expect(!yesterday.strain.isFinal)
        #expect(try #require(Self.all.dropLast(3).last?.record).strain.isFinal)
    }

    /// From noon on the morning's Recovery stays, even when data arrives late.
    @Test func recoveryIsFinalFromNoonOn() throws {
        let start = Self.today - 2
        var frozen = try #require(Self.all.last?.record.recovery)
        frozen.score.value = 33
        var context = Self.context
        context.frozenRecovery = [Self.today: frozen]
        let memories = Self.all.map(\.memory).filter { $0.day < start }
        #expect(Self.run(start...Self.today, memories: memories, context: context).last?.record.recovery.score.value == 33)
        context.now = Self.now.addingTimeInterval(-6 * 3_600)
        #expect(Self.run(start...Self.today, memories: memories, context: context).last?.record.recovery.score.value != 33)
    }

    @Test func otherAppsAddTheirPart() throws {
        var facts = AppFacts(day: Self.today - 1)
        facts.kcal = 2_000
        facts.protein = 151
        facts.tasksDone = 9
        facts.powerHours = 3
        facts.spending = [.init(category: "food", title: "Essen", amount: 24.5, currency: "EUR")]
        facts.foodHabits = ["logged"]
        var context = Self.context
        context.facts = [facts.day: facts]
        let start = Self.today - 2
        let result = Self.run(start...Self.today, memories: Self.all.map(\.memory).filter { $0.day < start }, context: context)
        let day = result[1].record, before = try #require(Self.all.dropLast().last?.record)
        #expect(day[.calories] == 2_000 && day[.protein] == 151 && day[.tasksDone] == 9 && day[.focusUnits] == 150 && day[.spending] == 24.5)
        // Focused work costs energy.
        #expect(try #require(day.energy.score.value) < #require(before.energy.score.value))
        #expect(result[0].record[.tasksDone] == nil)
    }

    @Test func aDayWithoutAnythingStaysEmpty() {
        let day = Self.today - 400
        var run = DayRun(range: day...day, slim: [], context: Self.context)
        let result = run.calculate(to: day, from: [])
        #expect(result.count == 1)
        #expect(result[0].record.isEmpty, "\(result[0].record.values)")
        for kind in ScoreKind.allCases { #expect(result[0].record.result(kind).value == nil) }
    }

    // MARK: Time zones

    static func zone(_ name: String) -> TimeZone { TimeZone(identifier: name)! }

    static func records(_ days: [HealthDay], _ range: ClosedRange<DayKey>, context: DayContext) -> [DayKey: DayRecord] {
        var run = DayRun(range: range, slim: days.map(\.slim), context: context)
        return Dictionary(uniqueKeysWithValues: run.calculate(to: range.upperBound, from: days).map { ($0.record.day, $0.record) })
    }

    /// The same days as Apple Health gives them for other borders between the days.
    static func read(_ spans: DaySpans, from all: [HealthDay]) -> [HealthDay] {
        var days = Dictionary(uniqueKeysWithValues: spans.spans.map {
            ($0.day, HealthDay(day: $0.day, timeZoneID: $0.timeZone.identifier, minuteCount: $0.minuteCount))
        })
        for old in all {
            for minute in 0..<old.minuteCount {
                let date = old.start.addingTimeInterval(Double(minute) * 60)
                guard let day = spans.day(of: date), let at = days[day]?.minute(of: date) else { continue }
                days[day]?.heartRate[at] = old.heartRate[minute]
                days[day]?.motion[at] = old.motion[minute]
                days[day]?.steps[at] = old.steps[minute]
                days[day]?.effort[at] = old.effort[minute]
            }
            for item in old.sleep { if let day = spans.day(of: item.start) { days[day]?.sleep.append(item) } }
            for item in old.workouts { if let day = spans.day(of: item.start) { days[day]?.workouts.append(item) } }
            for item in old.hrv { if let day = spans.day(of: item.date) { days[day]?.hrv.append(item) } }
            for item in old.respiratoryRate { if let day = spans.day(of: item.start) { days[day]?.respiratoryRate.append(item) } }
            for item in old.oxygen { if let day = spans.day(of: item.start) { days[day]?.oxygen.append(item) } }
            for item in old.wristTemperature { if let day = spans.day(of: item.start) { days[day]?.wristTemperature.append(item) } }
            days[old.day]?.restingHeartRate = old.restingHeartRate
        }
        return days.values.sorted { $0.day < $1.day }
    }

    /// Everything is calculated again while the person is far away: at home it was night all the same.
    @Test(arguments: ["America/Los_Angeles", "America/New_York", "Asia/Tokyo", "Asia/Kathmandu"])
    func thePastStaysTheSameFromFarAway(_ name: String) {
        var context = Self.context
        let range = Self.today - 60...Self.today - 1
        let home = Self.records(Self.demo.days, range, context: context)
        context.timeZone = Self.zone(name)
        let away = Self.records(Self.demo.days, range, context: context)
        for day in DayKey.range(Self.today - 60, Self.today - 5) {
            #expect(away[day]?.night == home[day]?.night, "\(day.text)")
            #expect(away[day]?.naps == home[day]?.naps, "\(day.text)")
            #expect(away[day]?.recovery == home[day]?.recovery, "\(day.text)")
            #expect(away[day]?.stress == home[day]?.stress, "\(day.text)")
            #expect(away[day]?.strain == home[day]?.strain, "\(day.text)")
        }
    }

    /// After landing the newest days are read again. The ones at home stay what they were, and nothing is lost or counts twice.
    @Test(arguments: ["America/New_York", "Asia/Tokyo"])
    func aFlightKeepsTheLastDaysAtHome(_ name: String) throws {
        let there = Self.zone(name), landed = Self.today - 10
        let known = Dictionary(uniqueKeysWithValues: DayKey.range(landed - 5, landed - 1).map { ($0, Self.zone) })
        let spans = DaySpans(from: landed - 2, to: landed, known: known, today: landed, current: there)
        let archive = Self.demo.days.filter { $0.day < landed - 2 } + Self.read(spans, from: Self.demo.days)
        var context = Self.context
        context.now = landed.start(in: there).addingTimeInterval(20 * 3_600)
        let range = landed - 40...landed
        let home = Self.records(Self.demo.days.filter { $0.day <= landed }, range, context: context)
        context.timeZone = there
        let away = Self.records(archive, range, context: context)
        for day in DayKey.range(landed - 10, landed - 1) {
            let a = try #require(away[day]), b = try #require(home[day])
            #expect(a.night == b.night && a.naps == b.naps, "\(day.text)")
            #expect(a.recovery == b.recovery, "\(day.text)")
            if day < landed - 1 { #expect(a.strain == b.strain, "\(day.text)") }
        }
        // The day of the flight has at least all that happened at home.
        let last = (try #require(away[landed - 1]), try #require(home[landed - 1]))
        #expect(try #require(last.0.strain.loadPoints) >= #require(last.1.strain.loadPoints) - 1e-9)

        let workouts = away.values.flatMap { $0.strain.parts.compactMap(\.workoutID) }
        #expect(workouts.count == Set(workouts).count)
        let end = try #require(spans.interval).end
        func steps(_ days: [HealthDay]) -> Double {
            days.reduce(0) { sum, day in
                sum + (0..<day.minuteCount).reduce(0) { $0 + (day.start.addingTimeInterval(Double($1) * 60) < end ? day.steps[$1] ?? 0 : 0) }
            }
        }
        #expect(steps(archive) == steps(Self.demo.days))
    }

    // MARK: What one day hands to the next

    /// The highest pulse of the first six weeks counts on after them, not only from the next first of the month on.
    @Test func theMaximumStaysWhenTheSetupEnds() throws {
        var days = Self.demo.days
        let index = try #require(days.firstIndex { $0.day == Self.today - 8 }), start = days[index].start.addingTimeInterval(17 * 3_600)
        days[index].workouts.append(WorkoutRecord(kind: .running, start: start, end: start.addingTimeInterval(2_400), effort: 10, peakHeartRate: 199))
        var context = Self.context
        // The setup ends in the middle of the month.
        context.startedOn = Self.today - 47
        let result = Self.records(days, Self.today - 10...Self.today, context: context)
        let before = try #require(result[context.setupEnd - 1]).strain.anchors.maximum
        #expect(before.source == .observed)
        for day in DayKey.range(context.setupEnd, Self.today) {
            #expect(try #require(result[day]).strain.anchors.maximum.bpm == before.bpm, "\(day.text)")
        }
    }

    @Test func aMorningWithoutHRVLeavesItToTheDay() throws {
        var days = Self.demo.days
        let day = Self.today - 1, night = try #require(Self.all.first { $0.record.day == day }?.record.night)
        for index in days.indices {
            for hour in 8..<22 {
                days[index].hrv.append(HRVSample(kind: .beatRMSSD, date: days[index].start.addingTimeInterval(Double(hour) * 3_600), milliseconds: 45))
            }
            days[index].hrv.removeAll { $0.date >= night.fellAsleep && $0.date <= night.wokeUp }
        }
        let result = try #require(Self.records(days, Self.today - 40...Self.today, context: Self.context)[day])
        #expect(result.recovery.hrvKind == nil)
        #expect(result.stress.reference?.hrvKind != nil)
    }

    /// The pulse of the half hour after a session is still training, also when only George knows it.
    @Test func afterASessionOnlyGeorgeKnowsThePulseMaySettle() throws {
        let session = try #require(Self.demo.strength.last { $0.start < Self.now.addingTimeInterval(-86_400) })
        let day = DayKey(session.start, timeZone: Self.zone)
        var days = Self.demo.days
        let index = try #require(days.firstIndex { $0.day == day })
        days[index].workouts.removeAll { $0.start < session.end && $0.end > session.start }
        let result = try #require(Self.records(days, Self.today - 60...Self.today, context: Self.context)[day])
        let after = result.stress.bins.filter { $0.start >= session.end && $0.start < session.end.addingTimeInterval(15 * 60) }
        #expect(!after.isEmpty && after.allSatisfy { $0.kind == .activity })
        // Every list shows it, with the points it brought, and the journal doesn't call it a day off.
        let workout = try #require(result.workouts.first { $0.georgeSessionID == session.id })
        #expect(workout.start == session.start && workout.kind.isStrength)
        #expect(result.strain.parts.contains { $0.workoutID == workout.id && $0.points > 0 })
        #expect(result.journal.first { $0.factorID == "restDay" }?.value == .no)
    }

    /// Two recordings of one session are one training, and the ratio of a week only counts where it means something.
    @Test func memoriesHoldWhatCounts() throws {
        for item in Self.all {
            let isHigh = [.high, .overreaching].contains(item.record.cardioLoad.status)
            #expect(item.memory.loadRatio == (isHigh ? item.record.cardioLoad.ratio : nil))
        }
        let session = try #require(Self.demo.strength.last { $0.start < Self.now.addingTimeInterval(-86_400) })
        let day = DayKey(session.start, timeZone: Self.zone)
        var days = Self.demo.days
        let index = try #require(days.firstIndex { $0.day == day }), middle = session.start.addingTimeInterval(session.end.timeIntervalSince(session.start) / 2)
        days[index].workouts.removeAll { $0.start < session.end && $0.end > session.start }
        days[index].workouts += [WorkoutRecord(kind: .strength, start: session.start, end: middle.addingTimeInterval(-60)),
                                 WorkoutRecord(kind: .strength, start: middle, end: session.end)]
        var run = DayRun(range: day...day, slim: days.map(\.slim), context: Self.context)
        #expect(run.calculate(to: day, from: days).last?.memory.strengthSessions == 1)
    }
}

/// Days that don't end at midnight, and what the other apps say about them.
@Suite("Odd evenings and unfinished logs")
struct DayEveningTests {
    typealias Days = DayRunTests
    static let today = Days.today, zone = Days.zone
    /// An evening that is long over, and the midnight that ends it.
    static let evening = today - 3, midnight = (today - 2).start(in: zone)

    /// The last days again, with something changed in what was measured or logged.
    static func run(facts: [AppFacts] = [], now: Date = Days.now, _ change: (inout [HealthDay]) -> Void = { _ in }) -> [DayKey: DayRecord] {
        var days = Days.demo.days
        change(&days)
        var context = Days.context
        context.now = now
        context.facts = Dictionary(uniqueKeysWithValues: facts.map { ($0.day, $0) })
        let start = today - 5
        let slim = days.filter { $0.day >= start - DayRun.slimDaysBefore && $0.day <= today + 1 }.map(\.slim)
        var run = DayRun(range: start...today, slim: slim, memories: Days.all.map(\.memory).filter { $0.day < start }, context: context)
        let records = run.calculate(to: today, from: days.filter { $0.day >= start - 2 }).map(\.record)
        return Dictionary(uniqueKeysWithValues: records.map { ($0.day, $0) })
    }

    static func at(_ hours: Double, _ day: DayKey = evening) -> Date { day.start(in: zone).addingTimeInterval(hours * 3_600) }

    static func reading(_ id: String, _ record: DayRecord?) -> JournalReading? { record?.journal.first { $0.factorID == id } }

    static func sleep(_ from: Date, _ to: Date) -> SleepSegmentRecord {
        SleepSegmentRecord(start: from, end: to, stage: .core, sourceID: "com.apple.health.demo", sourceName: "Demo Watch", productType: "Watch7,3")
    }

    // MARK: A night that goes on

    /// Asleep since 23:15. At ten past midnight that is no short night, and nobody gets a bad Recovery for it.
    @Test func aNightThatHasJustBegunIsNotJudged() throws {
        let start = Self.at(-0.75, Self.today)
        func records(asleepUntil end: Double, now: Double) -> [DayKey: DayRecord] {
            Self.run(now: Self.at(now, Self.today)) { days in
                for index in days.indices where days[index].day >= Self.today - 1 {
                    days[index].sleep.removeAll { $0.end > Self.at(-10, Self.today) }
                    if days[index].day == Self.today { days[index].sleep.append(Self.sleep(start, Self.at(end, Self.today))) }
                }
            }
        }
        let begun = records(asleepUntil: 0.1, now: 0.2), record = try #require(begun[Self.today])
        #expect(record.isNightRunning == true && record.night == nil && record.inBedOnly == nil && record.signals == nil)
        #expect(record.result(.sleep).state == .noData(.nightRunning) && record.recovery.score.state == .noData(.nightRunning))
        #expect([MetricID.timeAsleep, .sleepScore, .recovery, .sleepBank].allSatisfy { record.values[$0] == nil })
        // The hour of sleep still counts for the energy.
        #expect(record.energy.score.value != nil)
        // Awake for a moment after three hours: still going on, and the evening before ends where the sleep began.
        let later = records(asleepUntil: 2.25, now: 2.5)
        #expect(later[Self.today]?.isNightRunning == true && later[Self.today - 1]?.stress.window.end == start)
        HeraLanguage.$forced.withValue(true) {
            #expect(record.card(.sleep).summary == "Schlaf und Erholung kommen am Morgen." && record.card(.recovery).summary == record.card(.sleep).summary)
        }
        // Up at four after five and a half hours: that is a night, even if it goes on later.
        #expect(records(asleepUntil: 4.75, now: 4.9)[Self.today]?.night?.asleepMinutes == 330)
        // From five on a short night is a short night.
        let short = records(asleepUntil: 1, now: 5.1)[Self.today]
        #expect(short?.isNightRunning == nil && short?.night?.asleepMinutes == 105 && short?.recovery.score.value != nil)
    }

    @Test func anUnknownReasonFromANewerAppIsNoFault() throws {
        let reasons = try JSONDecoder().decode([NoDataReason].self, from: Data(#"["nightRunning","somethingNew"]"#.utf8))
        #expect(reasons == [.nightRunning, .nothingRecorded])
    }

    // MARK: Nina

    private func nina(_ day: DayKey, kcal: Double? = nil, protein: Double? = nil, water: Double? = nil, isLogged: Bool = true) -> AppFacts {
        var facts = AppFacts(day: day)
        facts.apps = ["nina"]
        (facts.kcal, facts.protein, facts.water) = (kcal, protein, water)
        if isLogged { facts.foodHabits = ["logged"] }
        return facts
    }

    /// Nina sends "logged" from the first bite on. That doesn't make breakfast the whole day.
    @Test func loggedInNinaDoesNotCloseToday() throws {
        let day = try #require(Self.run(facts: [nina(Self.today, kcal: 1_000, protein: 45)])[Self.today]?.nutrition)
        #expect(!day.isOver && !day.isNetEnergyFinal && day.metrics[.netEnergy] == nil)
        #expect(day.log == .soFar || day.log == .fewNutrients)
        #expect(day.score.state != .ready && day.quality(.energy) == nil && day.quality(.protein) == nil)
    }

    @Test func aPastDayInNinaIsJudgedByItsAmount() throws {
        let day = Self.today - 1
        let breakfast = try #require(Self.run(facts: [nina(day, kcal: 900, protein: 30)])[day])
        #expect(breakfast.nutrition.log == .halfLogged && breakfast.nutrition.score.value == nil && breakfast[.netEnergy] == nil)
        #expect(Self.reading("proteinGoal", breakfast)?.measured == 30 && Self.reading("proteinGoal", breakfast)?.value == nil, "the rest of the day is missing")
        let whole = try #require(Self.run(facts: [nina(day, kcal: 2_300, protein: 120)])[day])
        #expect(whole.nutrition.log != .halfLogged && whole[.netEnergy] != nil)
        // "Log Is Incomplete" in Nina: the calories arrive, "logged" doesn't.
        let marked = try #require(Self.run(facts: [nina(day, kcal: 2_300, protein: 120, isLogged: false)])[day])
        #expect(marked.nutrition.log == .halfLogged && marked.nutrition.score.value == nil && marked[.netEnergy] == nil && marked[.calories] == 2_300)
    }

    /// Water alone says nothing about the food that Apple Health knows.
    @Test func waterInNinaChangesNothingAboutTheFood() throws {
        let day = Self.today - 1
        let with = try #require(Self.run(facts: [nina(day, water: 900, isLogged: false)])[day]), without = try #require(Self.run()[day])
        #expect(with.nutrition.log == without.nutrition.log && with.nutrition.score == without.nutrition.score && with[.water] == 900)
    }

    // MARK: Falling asleep

    /// 19:30 to 19:55 on the sofa, and it is 20:30 now: the evening is still ahead.
    @Test func aDozeDoesNotEndTheDay() {
        let now = Self.at(20.5, Self.today)
        func today(doze: Bool) -> DayRecord? {
            Self.run(now: now) { days in
                guard doze, let index = days.firstIndex(where: { $0.day == Self.today }) else { return }
                days[index].sleep.append(Self.sleep(Self.at(19.5, Self.today), Self.at(19.92, Self.today)))
            }[Self.today]
        }
        let dozed = today(doze: true), awake = today(doze: false)
        #expect(dozed != nil && dozed?.journal == awake?.journal)
        for id in ["lateWorkout", "caffeineLate", "lateBedtime", "lastCaffeine"] { #expect(Self.reading(id, dozed)?.value == nil, "\(id)") }
    }

    /// The same doze with a hard run after it and the usual night: the answers are about the real night.
    @Test func answersAreAboutTheRealNight() {
        func record(doze: Bool) -> DayRecord? {
            Self.run { days in
                guard let index = days.firstIndex(where: { $0.day == Self.evening }) else { return }
                let run = DateInterval(start: Self.at(20.5), duration: 3_000)
                days[index].workouts = [WorkoutRecord(kind: .running, start: run.start, end: run.end, effort: 9)]
                for minute in days[index].minutes(of: run) { days[index].heartRate[minute] = 178 }
                days[index].caffeine = [TimedSample(start: Self.at(15), value: 90)]
                if doze { days[index].sleep.append(Self.sleep(Self.at(19.5), Self.at(19.92))) }
            }[Self.evening]
        }
        let dozed = record(doze: true), plain = record(doze: false)
        for id in ["lateWorkout", "caffeineLate", "lateBedtime", "lastCaffeine", "noise50"] {
            #expect(Self.reading(id, dozed) == Self.reading(id, plain), "\(id)")
        }
        #expect(Self.reading("lateWorkout", dozed)?.measured != nil)
    }

    // MARK: After midnight

    /// Coffee at 08:00 and 00:30, a hard run from 00:10 to 01:00, asleep at 02:30: all of it belongs to the evening.
    @Test func whatHappensAfterMidnightBelongsToTheEvening() throws {
        let run = DateInterval(start: Self.midnight.addingTimeInterval(600), duration: 3_000)
        let coffee = [TimedSample(start: Self.at(8), value: 80), TimedSample(start: Self.midnight.addingTimeInterval(1_800), value: 160)]
        let asleep = Self.midnight.addingTimeInterval(9_000)
        let records = Self.run { days in
            for index in days.indices {
                days[index].sleep.removeAll { $0.end > Self.at(18) && $0.start < Self.at(36) }
                guard days[index].day == Self.evening || days[index].day == Self.evening + 1 else { continue }
                days[index].workouts = []
                days[index].caffeine = coffee.filter { DayKey($0.start, timeZone: Self.zone) == days[index].day }
                days[index].totals[.caffeine] = days[index].caffeine.reduce(0) { $0 + $1.value }
                guard days[index].day == Self.evening + 1 else { continue }
                days[index].sleep.append(Self.sleep(asleep, Self.midnight.addingTimeInterval(9.5 * 3_600)))
                days[index].workouts = [WorkoutRecord(kind: .running, start: run.start, end: run.end, effort: 9)]
                for minute in days[index].minutes(of: run) { days[index].heartRate[minute] = 178 }
            }
        }
        let evening = records[Self.evening], next = records[Self.evening + 1]
        let left = try #require(Self.reading("caffeineLate", evening))
        #expect(left.value == .yes)
        // A little is still there from the day before.
        let before = Days.demo.days.first { $0.day == Self.evening - 1 }?.caffeine ?? []
        #expect(abs(try #require(left.measured) - CaffeineModel().peak(before + coffee, from: asleep)) < 0.01)
        #expect(Self.reading("lateWorkout", evening)?.value == .yes)
        #expect(Self.reading("lastCaffeine", evening)?.value == .time(ClockTime("00:30")!))
        #expect(Self.reading("caffeine", evening)?.measured == 240)
        // And not to the day after, which has nothing of its own.
        for id in ["caffeineLate", "lastCaffeine", "caffeine"] { #expect(Self.reading(id, next)?.value == nil, "\(id)") }
        // The totals stay with the calendar day, as in Apple Health.
        #expect(evening?[.caffeine] == 80 && next?[.caffeine] == 160)
    }

    /// Nobody knows whether a day without an entry was a day without coffee, also when there was one the day before.
    @Test func noEntryIsNoAnswer() {
        for before in [[], [TimedSample(start: Self.at(8, Self.evening - 1), value: 80)]] as [[TimedSample]] {
            let record = Self.run { days in
                for index in days.indices where days[index].day == Self.evening { days[index].caffeine = []; days[index].totals[.caffeine] = nil }
                for index in days.indices where days[index].day == Self.evening - 1 { days[index].caffeine = before }
            }[Self.evening]
            for id in ["caffeineLate", "lastCaffeine", "caffeine"] { #expect(Self.reading(id, record)?.value == nil && Self.reading(id, record)?.measured == nil, "\(id)") }
        }
    }
}
