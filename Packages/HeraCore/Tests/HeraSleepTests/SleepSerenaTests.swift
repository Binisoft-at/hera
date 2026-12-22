import Foundation
import HeraBase
import SerenaCore
import Testing
@testable import HeraSleep

/// There is one sleep score in the owner's apps: Hera's number has to be Serena's number.
@Suite("Same score as Serena")
struct SleepSerenaTests {
    typealias F = SleepFixture
    let evening = F.at(F.last, "20:00")

    private func compare(_ hera: [DayKey: SleepNight], _ serena: SleepAnalysis, _ comment: Comment? = nil,
                         location: SourceLocation = #_sourceLocation) throws {
        #expect(Set(hera.keys.map(\.text)) == Set(serena.days), comment, sourceLocation: location)
        for (day, night) in hera {
            let other = try #require(serena.nights[day.text], sourceLocation: location)
            let metrics = try #require(other.metrics), score = try #require(other.score), need = try #require(other.need)
            #expect(night.score.rounded == score.score, "\(day)", sourceLocation: location)
            #expect(night.score.drivers.filter(\.isAvailable).map(\.id) == score.contributors.map(\.id), sourceLocation: location)
            for part in score.contributors {
                let driver = try #require(SleepDriver(rawValue: part.id))
                #expect(abs((night.quality(driver) ?? -1) - Double(part.score)) < 1e-6, sourceLocation: location)
            }
            #expect(night.need.totalMinutes == need.totalMinutes, sourceLocation: location)
            #expect(night.need.parts.map(\.minutes) == need.parts.map(\.minutes), sourceLocation: location)
            #expect(night.bank.debtMinutes == other.debt?.minutes, sourceLocation: location)
            #expect(night.bank.balanceMinutes == SleepTrends.bank(other), sourceLocation: location)
            #expect(night.asleepMinutes == metrics.asleepMinutes, sourceLocation: location)
            #expect(night.latencyMinutes == metrics.latencyMinutes, sourceLocation: location)
            #expect(night.efficiency == metrics.efficiency * 100, sourceLocation: location)
            #expect(night.awakeMinutes == metrics.wasoMinutes, sourceLocation: location)
            #expect(night.awakenings == metrics.awakenings, sourceLocation: location)
            #expect(night.fellAsleep == metrics.sleepOnset && night.wokeUp == metrics.finalWake, sourceLocation: location)
        }
        if let latest = hera.values.max(by: { $0.day < $1.day }) {
            #expect(latest.regularity.index == serena.regularity.sri, sourceLocation: location)
        }
    }

    @Test func demoNights() throws {
        let demo = F.demo()
        // Serena's own way: her demo records go straight into her analysis.
        let serena = DayAnalysis.run(HealthDayRecord.input(demo.originals, logs: [], settings: SerenaSettings(),
                                                           clock: F.clock, now: evening))
        let hera = SleepEngine.analyse(days: F.days(demo.records, strain: demo.strain), profile: Profile(), timeZone: F.vienna)
        #expect(hera.count == 45)
        try compare(hera, serena)
        // The demo has good and bad nights, otherwise equal scores would prove little.
        let scores = Set(hera.values.compactMap(\.score.rounded))
        #expect(scores.count > 15 && (scores.max() ?? 0) - (scores.min() ?? 0) > 25)
    }

    @Test func demoNightsWithEnteredBedTimes() throws {
        let demo = F.demo()
        let logs = DemoSleep.logs(endingOn: F.last.text, clock: F.clock)
        let serena = DayAnalysis.run(HealthDayRecord.input(demo.originals, logs: logs, settings: SerenaSettings(),
                                                           clock: F.clock, now: evening))
        let notes = Dictionary(uniqueKeysWithValues: logs.map {
            (DayKey($0.wakeDay)!, SleepNote(lightsOut: $0.inBedAt, wokeUp: $0.wokeAt, gotUp: $0.outOfBedAt))
        })
        let hera = SleepEngine.analyse(days: F.days(demo.records, strain: demo.strain), notes: notes, profile: Profile(),
                                       timeZone: F.vienna)
        try compare(hera, serena)
        #expect(hera[F.last]?.latencyMinutes != nil && hera[F.last]?.usesNote == true)
        #expect(hera[F.last - 40]?.latencyMinutes == nil && hera[F.last - 40]?.usesNote == false)
    }

    @Test func ownGoalAndSchedule() throws {
        let demo = F.demo()
        var settings = SerenaSettings()
        settings.sleepGoalMinutes = 450
        settings.schedule[0] = ScheduleDay(weekday: 1, wake: 330, bedtime: 21 * 60 + 15, alarmOn: true)
        settings.overrides = [AlarmOverride(wakeDay: F.last.text, wake: 400), AlarmOverride(wakeDay: (F.last - 3).text, skip: true)]
        settings.workdays = [1, 2, 3, 4]
        var mine = SleepSettings(oneOffs: [.init(day: F.last, wake: ClockTime(minutes: 400)), .init(day: F.last - 3, withoutAlarm: true)],
                                 workdays: [1, 2, 3, 4])
        mine.week[0] = .init(weekday: 1, wake: ClockTime(minutes: 330), bedtime: ClockTime(minutes: 21 * 60 + 15), alarm: true)
        let serena = F.serena(demo.records, strain: demo.strain, settings: settings, now: evening)
        let hera = SleepEngine.analyse(days: F.days(demo.records, strain: demo.strain), profile: Profile(sleepGoalMinutes: 450),
                                       settings: mine, timeZone: F.vienna)
        try compare(hera, serena)
    }

    @Test func aHalfYearOfUntidyNights() throws {
        var random = TestRandom(7)
        var records: [SleepSegmentRecord] = [], strain: [DayStrain] = []
        // From May to November: includes the end of summer time on 25 October.
        for offset in 0..<200 {
            let day = F.last - offset
            strain.append(DayStrain(day: day.text, exerciseMinutes: Double.random(in: 0...120, using: &random),
                                    activeEnergy: Double.random(in: 200...1_200, using: &random)))
            guard !Bool.random(probability: 0.08, using: &random) else { continue }
            var cursor = F.at(day - 1, "22:00").addingTimeInterval(Double.random(in: 0...10_800, using: &random))
            let end = cursor.addingTimeInterval(Double.random(in: 4...9.5, using: &random) * 3_600)
            if Bool.random(probability: 0.4, using: &random) {
                records.append(F.record(cursor.addingTimeInterval(-1_200), end.addingTimeInterval(600), .inBed, F.phone))
            }
            if Bool.random(probability: 0.2, using: &random) { records.append(F.record(cursor, end, .unspecified, F.app)) }
            guard !Bool.random(probability: 0.05, using: &random) else { continue }
            while cursor < end {
                let stage = [SleepStageKind.core, .core, .deep, .rem, .awake].randomElement(using: &random)!
                let next = cursor.addingTimeInterval(Double.random(in: 60...3_000, using: &random).rounded())
                records.append(F.record(cursor, next, stage))
                // Gaps and overlaps happen in real data.
                cursor = next.addingTimeInterval(Double.random(in: -120...300, using: &random).rounded())
            }
            if Bool.random(probability: 0.15, using: &random) {
                let nap = F.at(day, "14:00")
                records.append(F.record(nap, nap.addingTimeInterval(Double.random(in: 600...5_400, using: &random)), .unspecified))
            }
        }
        let serena = F.serena(records, strain: strain, now: evening)
        let hera = SleepEngine.analyse(days: F.days(records, strain: strain), profile: Profile(), timeZone: F.vienna)
        #expect(hera.count > 150)
        try compare(hera, serena)
        #expect(hera.values.contains { !$0.napsBefore.isEmpty } && hera.values.contains { $0.stages == nil })

        // Asking for a few nights only gives the same nights.
        let range = (F.last - 9)...(F.last - 2)
        let part = SleepEngine.analyse(days: F.days(records, strain: strain).shuffled(using: &random), range: range,
                                       profile: Profile(), timeZone: F.vienna)
        #expect(part == hera.filter { range.contains($0.key) })
        // And the days before it that matter are enough.
        let needed = F.days(records, strain: strain).filter { $0.day >= range.lowerBound - SleepEngine.historyDays }
        #expect(SleepEngine.analyse(days: needed, range: range, profile: Profile(), timeZone: F.vienna) == part)
    }

    @Test(arguments: ["03:30", "09:00", "20:00", "23:30"])
    func tonightIsSerenasPlan(_ time: String) throws {
        let demo = F.demo(), now = F.at(F.last, time)
        let logs = DemoSleep.logs(endingOn: F.last.text, clock: F.clock)
        let serena = DayAnalysis.run(HealthDayRecord.input(demo.originals, logs: logs, settings: SerenaSettings(),
                                                           clock: F.clock, now: now)).tonight
        let notes = Dictionary(uniqueKeysWithValues: logs.map {
            (DayKey($0.wakeDay)!, SleepNote(lightsOut: $0.inBedAt, wokeUp: $0.wokeAt, gotUp: $0.outOfBedAt))
        })
        let plan = try #require(SleepEngine.tonight(days: F.days(demo.records, strain: demo.strain), notes: notes,
                                                    profile: Profile(), now: now, timeZone: F.vienna))
        #expect(plan.day.text == serena.wakeDay)
        #expect(plan.lightsOut == serena.bedtime?.lightsOut && plan.windDown == serena.bedtime?.windDownAt)
        #expect(plan.wake == serena.bedtime?.wake && plan.hasAlarm == serena.plan.alarmOn)
        #expect(plan.need.totalMinutes == serena.need.totalMinutes && plan.latencyMinutes == serena.bedtime?.latencyMinutes)
        #expect(plan.bank?.debtMinutes == serena.debt.minutes)
    }

    @Test func defaultsAreSerenas() {
        let mine = SleepSettings().serena(goalMinutes: SleepSettings.goalMinutes(Profile()))
        #expect(mine == SerenaSettings())
    }
}

extension Bool {
    static func random(probability: Double, using generator: inout TestRandom) -> Bool {
        Double.random(in: 0..<1, using: &generator) < probability
    }
}
