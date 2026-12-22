import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraReadiness

/// Everything together, the way the app calls it: a made-up year from minutes to scores.
@Suite("A whole year")
struct YearTests {
    @Test func fromMinutesToScores() throws {
        var dice = Dice(42)
        let zone = Sample.vienna, first = DayKey(year: 2026, month: 1, day: 1), count = 365
        let days = (0..<count).map { first + $0 }
        let now = (days[count - 1] + 2).start(in: zone)

        // Made-up minutes: a night from about 23:30 to 7:10, gaps, a workout every third day.
        var health: [DayKey: HealthDay] = [:]
        var sleep: [DayKey: DateInterval] = [:]
        for day in days {
            let from = Sample.date(day - 1, "23:30", zone).addingTimeInterval(dice.roll(-1_800...1_800))
            // Every 40th night the watch lay on the table.
            if (day - first) % 40 != 0 { sleep[day] = DateInterval(start: from, end: Sample.date(day, "07:10", zone).addingTimeInterval(dice.roll(-1_200...1_200))) }
        }
        for day in days {
            var data = HealthDay(day: day, timeZoneID: zone.identifier, minuteCount: day.minuteCount(in: zone))
            let night = sleep[day], next = sleep[day + 1], base = dice.roll(50...58)
            for minute in stride(from: 0, to: data.minuteCount, by: 4) {
                let time = data.start.addingTimeInterval(Double(minute) * 60)
                let isAsleep = night.map { $0.contains(time) } ?? false || next.map { $0.contains(time) } ?? false
                if isAsleep || night != nil { data.heartRate[minute] = isAsleep ? base + dice.roll(-3...3) : base + dice.roll(8...30) }
            }
            if let night {
                data.hrv = (1...4).map { HRVSample(kind: .sdnn, date: night.start.addingTimeInterval(Double($0) * 5_400), milliseconds: dice.roll(30...60)) }
                data.respiratoryRate = (1...6).map { TimedSample(start: night.start.addingTimeInterval(Double($0) * 3_600), value: dice.roll(14...15.5)) }
                data.wristTemperature = [TimedSample(start: night.start, end: night.end, value: dice.roll(35.2...35.8))]
            }
            if (day - first) % 3 == 0 {
                data.workouts = [WorkoutRecord(kind: .running, start: Sample.date(day, "17:00", zone), end: Sample.date(day, "17:45", zone))]
            }
            health[day] = data
        }

        let clock = WorkClock(), began = clock.now
        var nights: [DayKey: NightSignals] = [:], recoveries: [DayKey: RecoveryDay] = [:], stress: [DayKey: StressDay] = [:]
        var energy: [EnergyInput] = []
        var scores: [DayKey: Double] = [:]
        for day in days {
            let asleep = [sleep[day]].compactMap { $0 }
            nights[day] = NightSignals(day: day, asleep: asleep, days: [health[day - 1], health[day]].compactMap { $0 })
            scores[day] = asleep.isEmpty ? nil : 60 + Double((day - first) % 30)
            recoveries[day] = RecoveryEngine.day(day, nights: nights, sleepScores: scores)
            let window = DayWindow(day: day, sleepStart: asleep.first?.start, nextSleepStart: sleep[day + 1]?.start, now: now, timeZone: zone)
            let sources = [health[day - 1], health[day], health[day + 1]].compactMap { $0 }.map { StressSource(health: $0, restMask: []) }
            let result = StressEngine.day(day, window: window, sources: sources, asleep: asleep, hrvKind: recoveries[day]?.hrvKind, history: stress)
            stress[day] = result
            energy.append(EnergyInput(stress: result, strain: [health[day - 1], health[day]].compactMap { $0 }.map { StrainCurve(total: 30, over: $0) }))
        }
        let energies = EnergyEngine.days(energy)
        let updates = BodySignalMonitor.run(days, nights: nights)
        let series = SignalMetrics.series(.hrv, nights: nights, hrvKind: .sdnn)
        let ranges = days.compactMap { UsualRange.of(.hrv, on: $0, series: series) }
        let took = clock.now - began

        #expect(updates.count == count && ranges.count == count && energies.count == count)
        #expect(recoveries.values.lazy.filter { $0.score.value != nil }.count > 340)
        #expect(stress.values.lazy.filter { $0.score.value != nil }.count > 330)
        #expect(energies.lazy.filter { $0.score.value != nil }.count > 340)
        for (a, b) in zip(days, days.dropFirst()) { #expect(stress[a]?.window.end == stress[b]?.window.start) }
        #expect(stress.values.compactMap(\.score.value).allSatisfy { (0...100).contains($0) })
        let metrics = SignalMetrics.values(night: nights[days[201]], recovery: recoveries[days[201]], stress: stress[days[201]], energy: energies[201])
        #expect(metrics[.recovery] == recoveries[days[201]]?.score.value && metrics[.stress] != nil && metrics[.energy] != nil && metrics[.sleepStress] != nil)
        // Slow, unoptimized test builds included. A quadratic pass over the history would take far longer.
        #expect(took < .seconds(30), "\(took)")
    }
}
