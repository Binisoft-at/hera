import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraBuddy
import HeraJournal
import HeraReadiness
import HeraSleep

/// The watch calculates the night with what the iPhone gave it in the evening. Both have to come to the same numbers.
@Suite("The night on the watch")
struct NightContextTests {
    static let zone = TimeZone(identifier: "Europe/Vienna") ?? .gmt
    /// 07:10 in Vienna.
    static let morning = ISO8601DateFormatter().date(from: "2026-12-15T06:10:00Z")!
    static let today = DayKey(morning, timeZone: zone)
    static let demo = DemoHealth(count: 130, now: morning, timeZone: zone)

    static func inputs(at now: Date) -> CalculationInputs {
        var person = Person(startedOn: today - 100)
        person.profile = DemoHealth.profile
        let checkIns = Dictionary(uniqueKeysWithValues: (2...20).map { (today - $0, CheckIn(energy: 3 + $0 % 3, body: 4, mood: 3)) })
        let drinks = [today - 1, today - 8].map { JournalAnswer(day: $0, factorID: "alcohol", value: .amount(2), source: .manual, changedAt: evening(9.5)) }
        return CalculationInputs(person: person, answers: drinks, modes: [today - 5: .rest], checkIns: checkIns, strength: demo.strength, now: now, timeZone: zone)
    }

    static func evening(_ hoursBefore: Double) -> Date { morning.addingTimeInterval(-hoursBefore * 3_600) }

    struct Pair {
        var phone: DayRecord, watch: DayRecord, snapshot: HeraSnapshot, moment: HeraSnapshot, wake: WakeState, context: NightContext
    }

    /// The whole way: the iPhone calculates in the evening and packs the context, in the morning both calculate.
    /// - Parameter known: what the iPhone has from Apple Health ends here, when that is before it calculates.
    static func pair(hoursBefore: Double = 9.5, known: Date? = nil, serena: SerenaBookTests.Folder? = nil, own change: (HealthDay) -> HealthDay = { $0 }) async throws -> Pair {
        let then = evening(hoursBefore), eve = DayKey(then, timeZone: zone)
        let store = MemoryDayStore(days: demo.days.filter { $0.day <= eve }.map { $0.known(at: known ?? then) }), calculator = DayCalculator(store: store)
        if let serena { _ = try await calculator.readSerena(in: serena.url) }
        _ = try await calculator.run(from: nil, inputs: inputs(at: then))
        let words = NightContext.Words(persona: .hera(), questions: [.init(id: "alcohol", title: "Alcohol", symbol: "wineglass")], alarm: nil)
        let made = try #require(try await calculator.nightContext(inputs(at: then), words: words))
        // Through the file, as on the way to the watch.
        let context = try JSONDecoder().decode(NightContext.self, from: JSONEncoder().encode(made))

        await store.add(demo.days)
        let result = try await calculator.run(from: today - 2, inputs: inputs(at: morning)), phone = try #require(result.records.last)
        var moment = HeraMoment(record: phone, series: result.series, profile: DemoHealth.profile, bedtime: result.tonight.bedtime, caffeine: result.tonight.caffeine,
                                forecast: result.tonight.forecast, questions: words.questions, questionsDay: today, now: morning, timeZone: zone)
        let watch = try #require(context.today(own: demo.days.filter { context.daysToRead(now: morning, timeZone: zone).contains($0.day) }.map(change), now: morning, timeZone: zone))
        (moment.wake, moment.readAt) = (watch.wake, morning)
        return Pair(phone: phone, watch: watch.record, snapshot: watch.snapshot, moment: moment.snapshot(persona: .hera()), wake: watch.wake, context: context)
    }

    @Test("The same day in every number, from the evening before, from noon and from two days ago", arguments: [9.5, 19, 33, 52])
    func same(hoursBefore: Double) async throws {
        let pair = try await Self.pair(hoursBefore: hoursBefore)
        #expect(pair.watch.night != nil && pair.watch.night == pair.phone.night)
        #expect(pair.watch.recovery == pair.phone.recovery && pair.watch.recovery.score.value != nil)
        #expect(pair.watch.target == pair.phone.target && pair.watch.strain == pair.phone.strain)
        #expect(pair.watch.energy == pair.phone.energy && pair.watch.stress == pair.phone.stress)
        #expect(pair.watch.cardioLoad == pair.phone.cardioLoad && pair.watch.body == pair.phone.body)
        #expect(pair.watch == pair.phone, "Everything else too")
    }

    /// The iPhone was open in the evening, before the watch's sleep existed, and again at once after waking up, before it had arrived.
    @Test("Made this morning without the night: the watch still reads the evening before")
    func madeThisMorning() async throws {
        let pair = try await Self.pair(hoursBefore: 0.5, known: Self.evening(9.5))
        #expect(pair.context.madeOn == Self.today && pair.context.daysToRead(now: Self.morning, timeZone: Self.zone) == Self.today - 1...Self.today)
        #expect(pair.watch.night != nil && pair.watch.night == pair.phone.night && pair.watch.recovery == pair.phone.recovery)
    }

    @Test("The watch says the same as the iPhone")
    func words() async throws {
        var pair = try await Self.pair()
        #expect(pair.snapshot.isFromWatch == true && pair.snapshot.questionsDay == Self.today)
        pair.snapshot.isFromWatch = nil
        #expect(pair.snapshot == pair.moment)
    }

    /// The watch has no food, no light, no moods, and its Apple Health lists the same sleep under another name.
    @Test("What only the iPhone knows doesn't move the scores of the night")
    func watchOnly() async throws {
        let pair = try await Self.pair { day in
            var day = day
            day.totals = day.totals.filter { HealthPart.night.contains(.total($0.key)) }
            for index in day.sleep.indices { (day.sleep[index].sourceID, day.sleep[index].sourceName) = ("com.apple.health.other", "Watch") }
            (day.sound, day.daylight, day.caffeine, day.mood) = ([], [], [], [])
            return day
        }
        #expect(pair.watch.night?.score == pair.phone.night?.score && pair.watch.night?.need == pair.phone.night?.need && pair.watch.night?.bank == pair.phone.night?.bank)
        #expect(pair.watch.recovery == pair.phone.recovery && pair.watch.energy == pair.phone.energy && pair.watch.stress == pair.phone.stress)
        #expect(pair.watch.target == pair.phone.target && pair.watch.strain == pair.phone.strain)
    }

    @Test("Without the permission on the watch there is no night, and nothing is made up")
    func nothingRead() async throws {
        let pair = try await Self.pair { HealthDay(day: $0.day, timeZoneID: $0.timeZoneID, minuteCount: $0.minuteCount) }
        #expect(pair.watch.night == nil && pair.watch.recovery.score.value == nil && pair.snapshot.nightEnd == nil)
        #expect(pair.wake == .noNight && pair.snapshot.settlesAt == nil)
        // The iPhone's numbers stay.
        #expect(HeraSnapshot.merged(own: pair.snapshot, phone: pair.moment)?.score(.sleep) == pair.moment.score(.sleep))
    }

    @Test("Serena's basic need counts on both before her night has arrived")
    func outlook() async throws {
        let folder = try SerenaBookTests.Folder(), then = Self.evening(9.5)
        try folder.write((2...30).map { .init(day: Self.today - $0) }, at: then, tonight: 515)
        let pair = try await Self.pair(serena: folder)
        #expect(pair.watch.night?.serena == nil && pair.watch.night?.need.baseMinutes == 480 && pair.watch.night == pair.phone.night)
        let other = try await Self.pair()
        #expect(other.watch.night?.need.isSerenas != true)
    }

    @Test("Too old, from the future or from another version: the watch waits for the iPhone")
    func usable() async throws {
        let context = try await Self.pair().context
        #expect(context.madeOn == Self.today - 1 && context.first == Self.today - 2)
        #expect(context.isUsable(now: Self.morning, timeZone: Self.zone) && context.isUsable(now: Self.morning.addingTimeInterval(86_400), timeZone: Self.zone))
        #expect(!context.isUsable(now: Self.morning.addingTimeInterval(2 * 86_400), timeZone: Self.zone))
        #expect(!context.isUsable(now: Self.morning.addingTimeInterval(-2 * 86_400), timeZone: Self.zone))
        #expect(context.today(own: [], now: Self.morning.addingTimeInterval(2 * 86_400), timeZone: Self.zone) == nil)
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(context)) as? [String: Any])
        old["engines"] = "day.v4"
        let other = try JSONDecoder().decode(NightContext.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(!other.isUsable(now: Self.morning, timeZone: Self.zone))
    }

    @Test("The watch asks for it in a message nothing else is mistaken for")
    func needed() {
        #expect(NightContext.isNeeded(in: NightContext.neededMessage) && !NightContext.isNeeded(in: WatchAction.refresh.message))
        #expect(WatchAction(message: NightContext.neededMessage) == nil && HeraSnapshot(message: NightContext.neededMessage) == nil)
    }

    @Test("Small enough, and without what is nobody's business on the watch")
    func size() async throws {
        let context = try await Self.pair().context, data = try JSONEncoder().encode(context)
        #expect(data.count < 1_200_000, "\(data.count)")
        #expect(context.full.count == 4 && context.lean.count == DayRun.slimDaysBefore - 2 && context.memories.allSatisfy(\.journal.isEmpty))
        #expect(context.parts.facts.values.allSatisfy { $0.spending.isEmpty && $0.taskTimes == nil })
    }

    // MARK: Pieces

    @Test("Holes are filled, known minutes stay, the larger total and every workout once")
    func filled() {
        var phone = HealthDay(day: Self.today, timeZoneID: Self.zone.identifier), watch = phone
        let id = UUID(), start = Self.today.start(in: Self.zone)
        (phone.heartRate[10], watch.heartRate[10], watch.heartRate[11]) = (60, 70, 71)
        (phone.totals[.steps], watch.totals[.steps], watch.totals[.activeEnergy]) = (900, 700, 50)
        phone.workouts = [WorkoutRecord(id: id, kind: .running, title: "Named", start: start, end: start + 600)]
        watch.workouts = [WorkoutRecord(id: id, kind: .running, start: start, end: start + 600), WorkoutRecord(id: UUID(), kind: .walking, start: start + 900, end: start + 1_200)]
        phone.hrv = [HRVSample(kind: .sdnn, date: start, milliseconds: 50)]
        watch.hrv = phone.hrv + [HRVSample(kind: .sdnn, date: start + 60, milliseconds: 55)]
        (watch.restingHeartRate, phone.restingHeartRate, phone.totals[.restingHeartRate]) = (51, 53, 53)
        let day = phone.filled(from: watch)
        #expect(day.heartRate[10] == 60 && day.heartRate[11] == 71 && day.totals[.steps] == 900 && day.totals[.activeEnergy] == 50)
        #expect(day.workouts.map(\.title) == ["Named", nil] && day.hrv.count == 2 && day.restingHeartRate == 51 && day.totals[.restingHeartRate] == 51)
        var again = phone
        again.readAt = Date()
        #expect(phone.saysTheSame(as: again) && !phone.saysTheSame(as: watch))
    }

    @Test("Sleep is counted once, and other devices keep theirs")
    func oneList() {
        func day(_ minutes: [Double], _ source: String, _ product: String? = "Watch7,3") -> HealthDay {
            var day = HealthDay(day: Self.today, timeZoneID: Self.zone.identifier), at = Self.today.start(in: Self.zone)
            for length in minutes {
                day.sleep.append(.init(start: at, end: at + length * 60, stage: .core, sourceID: source, sourceName: source, productType: product))
                at += length * 60
            }
            return day
        }
        func lengths(_ days: [HealthDay]) -> [Double] { days.flatMap(\.sleep).map { $0.end.timeIntervalSince($0.start) / 60 } }
        let known = day([60, 60], "com.apple.health.1"), own = [day([50, 70, 90], "com.apple.health.2")].named(like: [known].watchSleep)
        #expect(own[0].sleep.allSatisfy { $0.sourceID == "com.apple.health.1" })
        #expect(lengths([known].filled(from: own)) == [50, 70, 90])
        #expect(lengths([day([60, 60, 90], "com.apple.health.1")].filled(from: [day([60], "com.apple.health.2")].named(like: known.sleep[0]))) == [60, 60, 90])
        // A ring's night stays next to it, and an app on the watch keeps its name.
        #expect([day([300], "com.ring", nil)].filled(from: own)[0].sleep.count == 4)
        #expect([day([60], "com.app")].named(like: known.sleep[0])[0].sleep[0].sourceID == "com.app")
        #expect([HealthDay]().filled(from: own).count == 1 && [HealthDay]().watchSleep == nil)
    }

    @Test("The watch looks from a little before the usual time on, every quarter of an hour, until the night is over")
    func looks() {
        func at(_ time: String, _ day: DayKey = Self.today) -> Date { ClockTime(time)!.date(on: day, timeZone: Self.zone) }
        func next(_ now: Date, _ isSettled: Bool = false, alarm: Date? = nil) -> Date {
            NightLook.next(isSettled: isSettled, usualWake: { $0 == Self.today ? ClockTime("07:00") : ClockTime("08:30") }, alarm: alarm, now: now, timeZone: Self.zone)
        }
        #expect(next(at("22:00", Self.today - 1), true) == at("06:15"))
        #expect(next(at("03:00")) == at("06:15"))
        #expect(next(at("03:00"), alarm: at("05:30")) == at("04:45"))
        #expect(next(at("06:15")) == at("06:30") && next(at("10:50")) == at("11:05"))
        #expect(next(at("08:00"), true) == at("07:45", Self.today + 1) && next(at("11:00")) == at("07:45", Self.today + 1))
        // Up at 05:45 and settled five minutes later: whoever goes back to bed still gets the whole night.
        #expect(next(at("05:50"), true) == at("06:15") && next(at("06:20"), true) == at("06:35") && next(at("07:59"), true) == at("08:14"))
        #expect(NightLook.next(isSettled: false, usualWake: { _ in nil }, now: at("01:00"), timeZone: Self.zone) == at("05:15"))
    }

    @Test("A night that is over is calculated again when it went on after all, but not for a nap")
    func goesOn() {
        func at(_ time: String) -> Date { ClockTime(time)!.date(on: Self.today, timeZone: Self.zone) }
        func part(_ start: String, _ end: String, _ stage: SleepStageKind = .core) -> SleepSegmentRecord {
            .init(start: at(start), end: at(end), stage: stage, sourceID: "com.apple.health.1", sourceName: "Watch")
        }
        let night = [part("00:30", "05:45")]
        #expect(NightLook.isWorthIt(night, after: nil, now: at("06:05"), timeZone: Self.zone) && !NightLook.isWorthIt(night, after: at("05:45"), now: at("06:20"), timeZone: Self.zone))
        #expect(NightLook.isWorthIt(night + [part("06:05", "07:00")], after: at("05:45"), now: at("07:10"), timeZone: Self.zone))
        // The last part came late.
        #expect(NightLook.isWorthIt([part("00:30", "06:59")], after: at("06:20"), now: at("07:10"), timeZone: Self.zone))
        #expect(!NightLook.isWorthIt([part("00:30", "05:48"), part("05:48", "06:30", .awake), part("06:30", "07:00", .inBed)], after: at("05:45"), now: at("07:10"), timeZone: Self.zone))
        #expect(!NightLook.isWorthIt(night + [part("13:00", "13:40")], after: at("05:45"), now: at("14:00"), timeZone: Self.zone))
        #expect(!NightLook.isWorthIt([], after: nil, now: at("06:05"), timeZone: Self.zone) && !NightLook.isWorthIt(night, after: nil, now: at("23:00"), timeZone: Self.zone))
        // Up for two hours and asleep again, or back to bed after breakfast: still the same night.
        #expect(NightLook.isWorthIt([part("00:30", "04:10"), part("06:00", "08:00")], after: at("04:10"), now: at("08:05"), timeZone: Self.zone))
        #expect(NightLook.isWorthIt([part("00:30", "06:30"), part("08:15", "09:45")], after: at("06:30"), now: at("09:50"), timeZone: Self.zone))
    }

    @Test("Until the night is over, Sleep and Recovery are about right")
    func settles() {
        let record = MorningTests.record(), at = { MorningTests.at($0) }
        #expect(WakeState.asleep.settlesAt(record, now: at("06:50")) == at("08:18") && WakeState.asleep.settlesAt(record, now: at("08:30")) == nil)
        let up = MorningTests.awake("06:48", tellAt: "06:53", .steps)
        #expect(up.settlesAt(record, now: at("06:50")) == at("06:53") && up.settlesAt(record, now: at("06:53")) == nil && !up.isSettled(at: at("06:50")) && up.isSettled(at: at("06:53")))
        #expect(WakeState.noNight.settlesAt(record, now: at("06:50")) == nil && !WakeState.noNight.isSettled(at: at("06:50")))
        var sample = HeraSnapshot.sample(now: Self.morning)
        sample.day = DayKey(Self.morning)
        let settled = sample
        sample.settlesAt = Self.morning.addingTimeInterval(300)
        #expect(sample.isAbout(.sleep, at: Self.morning) && sample.isAbout(.recovery, at: Self.morning) && !sample.isAbout(.strain, at: Self.morning))
        #expect(!sample.isAbout(.sleep, at: Self.morning.addingTimeInterval(300)) && !sample.looksLike(settled))
    }

    // MARK: Two sources

    private func snapshot(_ sleep: Double?, _ strain: Double, day: DayKey = today, end: Double? = nil, readAt: Double) -> HeraSnapshot {
        func score(_ kind: ScoreKind, _ value: Double?) -> HeraSnapshot.Score {
            .init(result: value.map { ScoreResult(kind: kind, value: $0, state: .ready, engine: "t") } ?? .missing(kind, .noSleep, engine: "t"), word: "")
        }
        var snapshot = HeraSnapshot(day: day, updatedAt: Self.morning.addingTimeInterval(readAt * 60), scores: [score(.sleep, sleep), score(.recovery, sleep), score(.strain, strain), score(.energy, strain)],
                                    headline: "\(sleep ?? -1)")
        snapshot.nightEnd = end.map { Self.morning.addingTimeInterval($0 * 60) }
        snapshot.readAt = Self.morning.addingTimeInterval(readAt * 60)
        return snapshot
    }

    @Test("The iPhone has the last word as soon as it knows the night")
    func merging() throws {
        var own = snapshot(80, 5, end: -20, readAt: 0)
        own.isFromWatch = true
        own.questions = [.init(id: "own", title: "", symbol: "")]
        #expect(HeraSnapshot.merged(own: nil, phone: own) == own && HeraSnapshot.merged(own: own, phone: nil) == own && HeraSnapshot.merged(own: nil, phone: nil) == nil)
        // Locked since the evening, and woken up by a tap on the watch: yesterday's record with a new date.
        var evening = snapshot(70, 60, day: Self.today - 1, end: -1_460, readAt: 10)
        evening.presence = .quiet
        let first = try #require(HeraSnapshot.merged(own: own, phone: evening))
        #expect(first.day == Self.today && first.score(.sleep)?.result.value == 80 && first.presence == .quiet && first.questions.map(\.id) == ["own"])
        // Today, but without the night or with only the first part of it.
        var phone = snapshot(nil, 6, readAt: 5)
        phone.questions = [.init(id: "phone", title: "", symbol: "")]
        let second = try #require(HeraSnapshot.merged(own: own, phone: phone))
        #expect(second.score(.sleep)?.result.value == 80 && second.headline == "80.0" && second.questions.map(\.id) == ["phone"] && second.isFromWatch == true)
        #expect(HeraSnapshot.merged(own: own, phone: snapshot(40, 6, end: -120, readAt: 5))?.score(.recovery)?.result.value == 80)
        // The same night: hers wins, whatever it says.
        #expect(HeraSnapshot.merged(own: own, phone: snapshot(82, 6, end: -25, readAt: 5)) == snapshot(82, 6, end: -25, readAt: 5))
        // Unlocked for the first time hours after the night: it can still be without it, or have only the first part.
        #expect(HeraSnapshot.merged(own: own, phone: snapshot(nil, 6, readAt: 130))?.score(.sleep)?.result.value == 80)
        #expect(HeraSnapshot.merged(own: own, phone: snapshot(65, 6, end: -120, readAt: 130))?.score(.sleep)?.result.value == 80)
        // Corrected on the iPhone, long after the night.
        var corrected = snapshot(65, 6, end: -120, readAt: 130)
        corrected.isNightJudged = true
        #expect(HeraSnapshot.merged(own: own, phone: corrected)?.score(.sleep)?.result.value == 65)
        // The iPhone lies at home while the person is out: the night stays, the day goes on.
        let later = snapshot(80, 40, end: -20, readAt: 300), known = snapshot(82, 6, end: -20, readAt: 5)
        #expect(HeraSnapshot.merged(own: later, phone: known)?.scores.map(\.result.value) == [82, 82, 40, 40])
        #expect(HeraSnapshot.merged(own: snapshot(80, 7, end: -20, readAt: 10), phone: known) == known)
        // Tomorrow.
        #expect(HeraSnapshot.merged(own: own, phone: snapshot(nil, 0, day: Self.today + 1, readAt: 1_100))?.day == Self.today + 1)
    }

    @Test("Only a night is worth a transfer with priority")
    func news() {
        let evening = snapshot(70, 60, day: Self.today - 1, end: -1_460, readAt: -600), night = snapshot(80, 5, end: -20, readAt: 0)
        #expect(night.news(since: night) == .nothing && night.news(since: evening) == .night && night.news(since: nil) == .night)
        #expect(snapshot(nil, 0, readAt: 0).news(since: evening) == .something && snapshot(80, 9, end: -20, readAt: 60).news(since: night) == .something)
        #expect(snapshot(83, 5, end: -20, readAt: 5).news(since: night) == .night)
        #expect(snapshot(80, 5, end: -10, readAt: 5).news(since: night) == .nothing)
    }
}

private extension HealthDay {
    /// What Apple Health knew at a moment.
    func known(at moment: Date) -> HealthDay {
        var day = self
        let last = minute(of: moment) ?? (moment < start ? 0 : minuteCount)
        for minute in last..<max(last, minuteCount) { (day.heartRate[minute], day.motion[minute], day.steps[minute], day.effort[minute]) = (nil, nil, nil, nil) }
        day.sleep = sleep.filter { $0.end <= moment }
        day.hrv = hrv.filter { $0.date <= moment }
        for list in [\HealthDay.respiratoryRate, \.oxygen, \.wristTemperature, \.breathingDisturbances, \.sound, \.daylight, \.caffeine, \.mood] {
            day[keyPath: list] = self[keyPath: list].filter { $0.end <= moment }
        }
        day.workouts = workouts.filter { $0.end <= moment }
        day.mindful = mindful.filter { $0.end <= moment }
        if last < minuteCount {
            for metric in [MetricID.steps, .activeEnergy, .basalEnergy, .exerciseMinutes] { day.totals[metric] = totals[metric].map { $0 * Double(last) / Double(minuteCount) } }
        }
        return day
    }
}
