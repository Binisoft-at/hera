import Foundation
import Testing
@testable import HeraCore

@Suite("What has to be read again from Apple Health")
struct ReadingPlanTests {
    let today = DayKey("2026-12-10")!

    @Test("Reading goes back from today and can stop anywhere")
    func progress() throws {
        var progress = ReadingProgress()
        #expect(progress.oldest == nil)
        progress.readAgain(from: today - 5, upToDate: today)
        #expect(progress == ReadingProgress())
        progress.reached(today - 34)
        progress.reached(today - 48)
        #expect(progress.oldest == today - 48)
        #expect(try JSONDecoder().decode(ReadingProgress.self, from: JSONEncoder().encode(progress)) == progress)
    }

    @Test("A part that changed is read again, then reading goes on where it was")
    func again() {
        var progress = ReadingProgress(oldest: today - 3_000)
        progress.readAgain(from: today - 200, upToDate: today - 2)
        #expect(progress.oldest == today - 2)
        progress.reached(today - 100)
        #expect(progress.oldest == today - 100)
        progress.reached(today - 202)
        #expect(progress.oldest == today - 3_000)
        progress.reached(today - 3_014)
        #expect(progress.oldest == today - 3_014)
    }

    @Test("A second change during that doesn't lose the first")
    func twice() {
        var progress = ReadingProgress(oldest: today - 500)
        progress.readAgain(from: today - 200, upToDate: today - 2)
        progress.reached(today - 100)
        progress.readAgain(from: today - 60, upToDate: today - 2)
        progress.reached(today - 62)
        #expect(progress.oldest == today - 62)
        progress.reached(today - 200)
        #expect(progress.oldest == today - 500)
        // A change before everything that was read: its turn comes anyway.
        progress.readAgain(from: today - 900, upToDate: today - 700)
        #expect(progress.oldest == today - 500)
        progress.readAgain(from: today - 900, upToDate: today - 400)
        progress.reached(today - 501)
        #expect(progress.oldest == today - 501)
    }

    @Test("A change to a day that would be skipped isn't lost")
    func skipped() {
        var progress = ReadingProgress(oldest: today - 500)
        #expect(progress.hasRead(today - 500) && !progress.hasRead(today - 501))
        progress.readAgain(from: today - 200, upToDate: today - 2)
        #expect(progress.hasRead(today - 2) && !progress.hasRead(today - 100) && progress.hasRead(today - 300) && !progress.hasRead(today - 501))
        progress.readAgain(from: today - 300, upToDate: today - 2)
        progress.reached(today - 200)
        #expect(progress.oldest == today - 200)
        progress.reached(today - 300)
        #expect(progress.oldest == today - 500)
        #expect(!ReadingProgress().hasRead(today))
    }

    @Test("Added values name their days, a deletion alone means the last weeks")
    func changes() {
        #expect(ReadingPlan.days([HealthChange(), HealthChange(added: [today - 7, today - 6])], today: today) == [today - 7, today - 6])
        #expect(ReadingPlan.days([HealthChange(added: [today - 1], hasDeletions: true)], today: today) == [today - 1])
        let deleted = ReadingPlan.days([HealthChange(added: [today - 90]), HealthChange(hasDeletions: true)], today: today)
        #expect(deleted.count == 31 && deleted.contains(today - 29) && deleted.contains(today - 90))
    }

    @Test("Something allowed later has older values, something new hasn't")
    func lateKinds() {
        let oldest = ["steps": today - 2_000, "weight": today - 400, "glucose": today - 1]
        #expect(ReadingPlan.lateKinds(oldest, seen: ["steps"], read: today - 2) == today - 400)
        #expect(ReadingPlan.lateKinds(oldest, seen: ["steps", "weight"], read: today - 2) == nil)
        #expect(ReadingPlan.lateKinds([:], seen: [], read: today) == nil)
    }

    @Test("Neighbouring days become one query")
    func stretches() {
        let days = [today, today - 1, today - 3, today - 10, today - 11, today - 40]
        #expect(days.stretches(longest: 14) == [today - 3...today, today - 11...today - 10, today - 40...today - 40])
        let long = DayKey.range(today - 29, today).stretches(longest: 14)
        #expect(long == [today - 13...today, today - 27...today - 14, today - 29...today - 28])
        #expect([DayKey]().stretches(longest: 14).isEmpty)
    }

    @Test("What couldn't be read keeps its earlier values")
    func keeping() {
        let zone = "Europe/Vienna", at = today.start(in: TimeZone(identifier: zone)!)
        var earlier = HealthDay(day: today, timeZoneID: zone), now = HealthDay(day: today, timeZoneID: zone, minuteCount: 1_500)
        earlier.totals = [.steps: 5_000, .weight: 80, .restingHeartRate: 52]
        earlier.restingHeartRate = 52
        earlier.heartRate[10] = 60
        earlier.hrv = [HRVSample(kind: .sdnn, date: at, milliseconds: 40), HRVSample(kind: .beatRMSSD, date: at, milliseconds: 30)]
        earlier.oxygen = [TimedSample(start: at, value: 97)]
        now.totals = [.steps: 9_000]
        now.hrv = [HRVSample(kind: .sdnn, date: at, milliseconds: 55)]
        now.heartRate[1_450] = 90
        now.keep([.total(.weight), .restingHeartRate, .hrv(.beatRMSSD), .oxygen, .total(.water)], from: earlier)
        #expect(now.totals == [.steps: 9_000, .weight: 80, .restingHeartRate: 52] && now.restingHeartRate == 52)
        #expect(now.hrv.map(\.milliseconds) == [55, 30] && now.oxygen == earlier.oxygen)
        #expect(now.heartRate[10] == nil && now.heartRate[1_450] == 90)
        now.keep([.heartRate], from: earlier)
        #expect(now.heartRate[10] == 60 && now.heartRate.count == 1_500 && now.heartRate.known == 1)
    }

    @Test("A workout keeps its effort and pulse when only they can't be read")
    func workoutDetails() {
        let start = Date(timeIntervalSince1970: 1_790_000_000), id = UUID()
        func workout(_ id: UUID, effort: Double? = nil, peak: Double? = nil, kcal: Double) -> WorkoutRecord {
            WorkoutRecord(id: id, kind: .running, start: start, end: start.addingTimeInterval(1_800), activeKcal: kcal, effort: effort, peakHeartRate: peak)
        }
        var earlier = HealthDay(day: today), now = HealthDay(day: today)
        earlier.workouts = [workout(id, effort: 7, peak: 171, kcal: 300)]
        now.workouts = [workout(id, kcal: 310), workout(UUID(), kcal: 90)]
        now.keep([.workoutDetails], from: earlier)
        #expect(now.workouts.map(\.effort) == [7, nil] && now.workouts.map(\.peakHeartRate) == [171, nil])
        #expect(now.workouts.map(\.activeKcal) == [310, 90])
        #expect(Set<HealthPart>([.workouts]).withDependents == [.workouts, .workoutDetails])
        // Both missing: the earlier workouts stay as they were, whichever part comes first.
        now.keep([.workouts, .workoutDetails], from: earlier)
        #expect(now.workouts == earlier.workouts)
    }

    @Test("The fasting glucose belongs to the night it was made from")
    func fasting() {
        #expect(Set<HealthPart>([.sleep, .steps]).withDependents == [.sleep, .steps, .total(.glucoseFasting)])
        #expect(Set<HealthPart>([.steps]).withDependents == [.steps])
        var earlier = HealthDay(day: today), now = HealthDay(day: today)
        earlier.totals = [.glucoseAverage: 95, .glucoseFasting: 91]
        now.totals = [.glucoseAverage: 98]
        now.keep([.sleep], from: earlier)
        #expect(now.totals == [.glucoseAverage: 98, .glucoseFasting: 91])
        // A new day without its night: a value made from half of it would be a guess.
        now.totals[.glucoseFasting] = 120
        now.keep([.sleep], from: HealthDay(day: today))
        #expect(now.totals == [.glucoseAverage: 98])
    }
}
