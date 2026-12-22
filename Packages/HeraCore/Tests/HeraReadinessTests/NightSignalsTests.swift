import Foundation
import HeraBase
import Testing
@testable import HeraReadiness

@Suite("Night signals")
struct NightSignalsTests {
    let day = Sample.day

    /// Asleep 23:00–03:00 and 03:30–07:00, heart rate every 5 minutes.
    private func plainNight(rate: (Int) -> Double = { _ in 55 }) -> (asleep: [DateInterval], days: [HealthDay]) {
        var before = Sample.healthDay(day - 1), today = Sample.healthDay(day)
        for minute in stride(from: 0, to: 1_440, by: 5) {
            before.heartRate[minute] = minute >= 1_380 ? rate(minute - 1_440) : 80
            today.heartRate[minute] = minute < 420 && !(180..<210).contains(minute) ? rate(minute) : 90
        }
        let asleep = [DateInterval(start: Sample.date(day - 1, "23:00"), end: Sample.date(day, "03:00")),
                      DateInterval(start: Sample.date(day, "03:30"), end: Sample.date(day, "07:00"))]
        return (asleep, [before, today])
    }

    @Test func heartRateComesOnlyFromSleep() throws {
        let night = plainNight { Double(50 + (($0 % 3) + 3) % 3) }
        let signals = try #require(NightSignals(day: day, asleep: night.asleep, days: night.days))
        #expect(signals.asleepMinutes == 450 && signals.heartRatePieces == 90)
        #expect(signals.sleepingHeartRate == 51)
    }

    @Test func aPieceIsAMeanAndTheNightAMedian() throws {
        var night = plainNight()
        // One minute-dense stretch must not weigh more than a sparse one.
        for minute in 0..<60 { night.days[1].heartRate[minute] = 100 }
        let signals = try #require(NightSignals(day: day, asleep: night.asleep, days: night.days))
        #expect(signals.heartRatePieces == 90 && signals.sleepingHeartRate == 55)
    }

    @Test func tooFewPiecesGiveNoHeartRate() throws {
        var today = Sample.healthDay(day)
        for piece in 0..<19 { today.heartRate[piece * 5] = 50 }
        let asleep = [DateInterval(start: Sample.date(day, "00:00"), end: Sample.date(day, "07:00"))]
        let few = try #require(NightSignals(day: day, asleep: asleep, days: [today]))
        #expect(few.sleepingHeartRate == nil && few.heartRatePieces == 19)
        today.heartRate[95] = 50
        #expect(NightSignals(day: day, asleep: asleep, days: [today])?.sleepingHeartRate == 50)
    }

    @Test func hrvKindsStayApartAndMindfulReadingsAreLeftOut() throws {
        var night = plainNight()
        let at = { (time: String) in Sample.date(day, time) }
        night.days[1].hrv = [
            HRVSample(kind: .sdnn, date: at("01:00"), milliseconds: 40), HRVSample(kind: .sdnn, date: at("02:00"), milliseconds: 50),
            HRVSample(kind: .sdnn, date: at("04:00"), milliseconds: 45),
            HRVSample(kind: .sdnn, date: at("03:15"), milliseconds: 200), // awake
            HRVSample(kind: .sdnn, date: at("06:35"), milliseconds: 150), // mindful
            HRVSample(kind: .sdnn, date: at("05:00"), milliseconds: -3), HRVSample(kind: .sdnn, date: at("05:01"), milliseconds: .nan),
            HRVSample(kind: .nativeRMSSD, date: at("01:30"), milliseconds: 60),
        ]
        night.days[1].mindful = [DateInterval(start: at("06:30"), end: at("06:40"))]
        let signals = try #require(NightSignals(day: day, asleep: night.asleep, days: night.days))
        #expect(signals.hrv.map(\.kind) == [.nativeRMSSD, .sdnn])
        let sdnn = try #require(signals.hrv(.sdnn))
        #expect(sdnn.readings == 3 && isClose(sdnn.milliseconds, 45, 1e-9))
        #expect(isClose(sdnn.lnSpread, try #require(Stats.sd([40, 50, 45].map { log($0) })), 1e-12))
        #expect(signals.hrv(.nativeRMSSD)?.lnSpread == nil && signals.hrv(.beatRMSSD) == nil && signals.hrv(nil) == nil)
    }

    @Test func otherSignals() throws {
        var night = plainNight()
        let at = { (time: String) in Sample.date(day, time) }
        night.days[1].respiratoryRate = [TimedSample(start: at("01:00"), value: 14), TimedSample(start: at("02:00"), value: 16),
                                         TimedSample(start: at("12:00"), value: 30)]
        night.days[1].oxygen = [97, 96, 70].enumerated().map { TimedSample(start: at("0\($0.offset + 4):10"), value: $0.element) }
        // The nap's temperature starts later, the night's one covers the night and was stored with the evening before.
        night.days[0].wristTemperature = [TimedSample(start: Sample.date(day - 1, "23:00"), end: at("07:00"), value: 35.6)]
        night.days[1].wristTemperature = [TimedSample(start: at("06:50"), end: at("08:00"), value: 34)]
        night.days[1].breathingDisturbances = [TimedSample(start: at("00:10"), end: at("06:50"), value: 2.5)]
        night.days[1].restingHeartRate = 58
        night.days[0].restingHeartRate = 61
        let signals = try #require(NightSignals(day: day, asleep: night.asleep, days: night.days))
        #expect(signals.respiratoryRate == 15 && signals.respiratoryReadings == 2)
        #expect(signals.oxygen == 96 && signals.oxygenReadings == 3)
        #expect(signals.wristTemperature == 35.6 && signals.breathingDisturbances == 2.5 && signals.restingHeartRate == 58)
    }

    @Test func twoOxygenReadingsAreNotEnough() throws {
        var night = plainNight()
        night.days[1].oxygen = [TimedSample(start: Sample.date(day, "01:00"), value: 91), TimedSample(start: Sample.date(day, "02:00"), value: 92)]
        let signals = try #require(NightSignals(day: day, asleep: night.asleep, days: night.days))
        #expect(signals.oxygen == nil && signals.oxygenReadings == 2)
    }

    @Test func noSleepNoSignals() {
        #expect(NightSignals(day: day, asleep: [], days: [Sample.healthDay(day)]) == nil)
        let moment = Sample.date(day, "01:00")
        #expect(NightSignals(day: day, asleep: [DateInterval(start: moment, end: moment)], days: []) == nil)
    }

    @Test func sleepWithoutAnyDataIsEmptyNotZero() throws {
        let asleep = [DateInterval(start: Sample.date(day, "00:00"), end: Sample.date(day, "06:00"))]
        let signals = try #require(NightSignals(day: day, asleep: asleep, days: [Sample.healthDay(day)]))
        #expect(signals == NightSignals(day: day, asleepMinutes: 360))
    }

    @Test(arguments: ["2026-03-29", "2026-10-25"])
    func clockChangeNights(_ text: String) throws {
        let day = try #require(DayKey(text))
        var today = Sample.healthDay(day)
        let asleep = [DateInterval(start: Sample.date(day, "00:00"), end: Sample.date(day, "06:00"))]
        let hours = text.hasPrefix("2026-03") ? 5 : 7
        for minute in 0..<today.minuteCount { today.heartRate[minute] = minute < hours * 60 ? 52 : 99 }
        let signals = try #require(NightSignals(day: day, asleep: asleep, days: [today]))
        #expect(signals.asleepMinutes == Double(hours * 60))
        #expect(signals.heartRatePieces == hours * 12 && signals.sleepingHeartRate == 52)
    }

    @Test func overlappingSourcesCountOnce() throws {
        let night = plainNight()
        let twice = night.asleep + [DateInterval(start: Sample.date(day, "01:00"), end: Sample.date(day, "02:00"))]
        #expect(NightSignals(day: day, asleep: twice, days: night.days) == NightSignals(day: day, asleep: night.asleep, days: night.days))
    }

    @Test func survivesStorage() throws {
        let night = Sample.night(day, hrv: 44, heartRate: 55)
        let data = try JSONEncoder().encode([day: night])
        #expect(try JSONDecoder().decode([DayKey: NightSignals].self, from: data) == [day: night])
    }
}
