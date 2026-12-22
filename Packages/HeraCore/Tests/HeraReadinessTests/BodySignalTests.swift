import Foundation
import HeraBase
import Testing
@testable import HeraReadiness

@Suite("Body signals")
struct BodySignalTests {
    let day = Sample.day

    private func night(heartRate: Double, breaths: Double, temperature: Double, hrv: Double) -> BodyNight? {
        var nights = Sample.history()
        nights[day] = Sample.night(day, hrv: hrv, heartRate: heartRate, breaths: breaths, temperature: temperature)
        return BodySignalMonitor.night(day, nights: nights)
    }

    private func points(_ night: BodyNight?, _ signal: RecoveryDriver) -> Double? { night?.parts.first { $0.signal == signal }?.points }

    @Test func workedExamples() {
        let a = night(heartRate: 63, breaths: 17, temperature: 36.2, hrv: 32)
        #expect(isClose(points(a, .sleepingHeartRate), 1.911) && points(a, .respiratoryRate) == 3)
        #expect(isClose(points(a, .wristTemperature), 2.617) && isClose(points(a, .hrv), 0.306))
        #expect(isClose(a?.index, 7.834, 0.002) && a?.hardCount == 3)
        #expect(BodySignalMonitor.update(BodyEpisode(), on: day, night: a, context: []).level == .strong)

        let b = night(heartRate: 60, breaths: 14.8, temperature: 35.5, hrv: 33)
        #expect(isClose(b?.index, 1.105, 0.002) && BodySignalMonitor.update(BodyEpisode(), on: day, night: b, context: []).level == nil)

        let c = night(heartRate: 60, breaths: 15.7, temperature: 35.9, hrv: 33)
        #expect(isClose(c?.index, 3.186, 0.002) && BodySignalMonitor.update(BodyEpisode(), on: day, night: c, context: []).level == .notice)
    }

    @Test func smallShiftsOfAVeryRegularSleeperDontCount() {
        var nights: [DayKey: NightSignals] = [:]
        for offset in 1...60 { nights[day - offset] = Sample.night(day - offset, hrv: 44, heartRate: 50, breaths: 14, temperature: 35) }
        nights[day] = Sample.night(day, hrv: 44, heartRate: 51.9, breaths: 14.59, temperature: 35.19)
        #expect(BodySignalMonitor.night(day, nights: nights)?.index == 0)
    }

    @Test func needsTwoComparableSignalsAndFourteenNights() {
        var nights = Sample.history(13)
        nights[day] = Sample.night(day, hrv: 30, heartRate: 70, breaths: 18)
        #expect(BodySignalMonitor.night(day, nights: nights) == nil)
        nights = Sample.history(14)
        nights[day] = Sample.night(day, hrv: 30, heartRate: 70, breaths: 18)
        #expect(BodySignalMonitor.night(day, nights: nights) != nil)
        nights[day] = Sample.night(day, hrv: 30, heartRate: 70, breaths: nil, temperature: nil)
        #expect(BodySignalMonitor.night(day, nights: nights) == nil)
    }

    /// Goes through nights with these indexes; two hard signals carry each of them. nil = no data.
    private func run(_ indexes: [Double?], context: [Int: Set<BodyContext>] = [:]) -> [BodyUpdate] {
        var episode = BodyEpisode()
        return indexes.enumerated().map { offset, index in
            let date = day + offset
            let night = index.map { value in
                BodyNight(day: date, parts: [.init(signal: .sleepingHeartRate, value: 60, typical: 54, points: value / 2),
                                             .init(signal: .respiratoryRate, value: 16, typical: 14.7, points: value / 2)])
            }
            let update = BodySignalMonitor.update(episode, on: date, night: night, context: context[offset] ?? [])
            episode = update.episode
            return update
        }
    }

    @Test func twoNightsInARowMakeAnAlertAndOnePush() {
        let updates = run([0, 2.2, 3, 3, 3, 0.5, 0.5])
        #expect(updates.map(\.level) == [nil, .notice, .notice, .alert, .alert, nil, nil])
        #expect(updates.map(\.isPush) == [false, false, false, true, false, false, false])
        #expect(updates.map(\.episode.isActive) == [false, false, false, true, true, true, false])
        #expect(updates[6].episode.endedOn == day + 6)
        #expect(updates[6].episode.isSettling(on: day + 20) && !updates[6].episode.isSettling(on: day + 21) && !BodyEpisode().isSettling(on: day))
    }

    @Test func aGapBreaksTheRow() {
        #expect(run([3, nil, 3]).map(\.level) == [.notice, nil, .notice])
    }

    @Test func atLeastAWeekBetweenPushes() {
        let updates = run([5, 0, 0, 5, 0, 0, 0, 5])
        #expect(updates.map(\.isPush) == [true, false, false, false, false, false, false, true])
        #expect(updates[3].level == .strong && updates[3].episode.isActive)
    }

    @Test func anExplanationSilencesTwoNightsButNotTheThird() {
        let once = run([5, 0, 0], context: [0: [.alcohol]])
        #expect(once[0].level == .strong && !once[0].isPush && once[0].context == [.alcohol])
        let long = run([3, 3, 3, 3], context: [0: [.alcohol], 1: [.hardTraining]])
        #expect(long.map(\.isPush) == [false, false, true, false])
        #expect(long[1].context == [.alcohol, .hardTraining] && long[2].context == [.hardTraining] && long[3].context.isEmpty)
    }

    @Test func aForgottenEpisodeEnds() {
        let updates = run([5] + Array(repeating: nil, count: 15))
        #expect(updates[13].episode.isActive && !updates[14].episode.isActive)
    }

    @Test func calmNightsAroundAGapAreNotInARow() {
        let gap = run([3, 3, 0.5, nil, nil, nil, 0.5, 0.5])
        #expect(gap.map(\.episode.isActive) == [false, true, true, true, true, true, true, false])
        // Whoever wears the watch every other night doesn't keep the episode open for ever.
        let everyOther = run([3, 3] + (0..<20).map { $0 % 2 == 0 ? nil : 0.5 })
        #expect(everyOther[14].episode.isActive && !everyOther[15].episode.isActive && everyOther[15].episode.endedOn == day + 15)
    }

    @Test func runGoesThroughTheHistoryInOrder() {
        var nights = Sample.history(60)
        for offset in 0...1 { nights[day + offset] = Sample.night(day + offset, hrv: 33, heartRate: 61, breaths: 15.9, temperature: 35.9) }
        let updates = BodySignalMonitor.run([day + 1, day, day - 1], nights: nights)
        #expect(updates.map(\.day) == [day - 1, day, day + 1])
        #expect(updates.map(\.level) == [nil, .notice, .alert], "\(updates.map { $0.night?.index })")
        #expect(updates[2].isPush)
        #expect(BodySignalMonitor.run([], nights: nights).isEmpty)
    }

    @Test func contextFromTheDayBefore() {
        #expect(BodySignalMonitor.context(strainYesterday: 80) == [.hardTraining] && BodySignalMonitor.context(strainYesterday: 79.9).isEmpty)
        #expect(BodySignalMonitor.context(strainYesterday: nil, alcoholYesterday: true, timeZoneChangeHours: -2, vaccination: true, altitude: true)
            == [.alcohol, .travel, .vaccination, .altitude])
        #expect(BodySignalMonitor.context(strainYesterday: .nan, timeZoneChangeHours: 1).isEmpty)
    }

    @Test func survivesStorage() throws {
        let update = run([3, 3], context: [0: [.travel]])[1]
        #expect(try JSONDecoder().decode(BodyUpdate.self, from: JSONEncoder().encode(update)) == update)
    }
}

@Suite("Fatigue")
struct FatigueTests {
    let day = Sample.day

    /// 60 usual nights, then `tired` nights with low HRV and a raised heart rate that end on `day`.
    private func nights(tired: Int, hrv: Double = 33, heartRate: Double = 60) -> [DayKey: NightSignals] {
        var result = Sample.history(60, before: day - tired + 1)
        for offset in 0..<tired { result[day - offset] = Sample.night(day - offset, hrv: hrv, heartRate: heartRate) }
        return result
    }

    @Test func needsAllThreeSigns() {
        let tired = nights(tired: 8)
        #expect(FatigueMonitor.flag(on: day, nights: tired, loadRatio: [day - 1: 1.31]) == FatigueFlag(day: day, loadRatio: 1.31))
        #expect(FatigueMonitor.flag(on: day, nights: tired, loadRatio: [day - 1: 1.3]) == nil)
        #expect(FatigueMonitor.flag(on: day, nights: tired, loadRatio: [day - 3: 2]) == nil)
        #expect(FatigueMonitor.flag(on: day, nights: nights(tired: 8, hrv: 44), loadRatio: [day: 2]) == nil)
        #expect(FatigueMonitor.flag(on: day, nights: nights(tired: 8, heartRate: 54), loadRatio: [day: 2]) == nil)
        #expect(FatigueMonitor.flag(on: day, nights: nights(tired: 1), loadRatio: [day: 2]) == nil)
    }

    @Test func badMorningsCountToo() {
        let tired = nights(tired: 8), low = CheckIn(energy: 2, body: 2, mood: 3)
        let flag = FatigueMonitor.flag(on: day, nights: tired, loadRatio: [:], checkIns: [day: CheckIn(energy: 2, body: 2, mood: 2), day - 1: low])
        #expect(flag?.loadRatio == nil && isClose(flag?.checkIn, 13.0 / 6, 1e-9))
        #expect(FatigueMonitor.flag(on: day, nights: tired, loadRatio: [:], checkIns: [day: CheckIn(energy: 1)]) == nil)
    }

    @Test func quietAfterACardAndDuringAnEpisode() {
        let tired = nights(tired: 8), load = [day: 1.5]
        #expect(FatigueMonitor.flag(on: day, nights: tired, loadRatio: load, lastShown: day - 13) == nil)
        #expect(FatigueMonitor.flag(on: day, nights: tired, loadRatio: load, lastShown: day - 14) != nil)
        var episode = BodyEpisode()
        #expect(FatigueMonitor.flag(on: day, nights: tired, loadRatio: load, episode: episode) != nil)
        episode.isActive = true
        #expect(FatigueMonitor.flag(on: day, nights: tired, loadRatio: load, episode: episode) == nil)
        #expect(FatigueMonitor.flag(on: day, nights: [:], loadRatio: load) == nil)
    }
}
