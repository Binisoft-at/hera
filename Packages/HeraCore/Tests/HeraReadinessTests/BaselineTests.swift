import Foundation
import HeraBase
import Testing
@testable import HeraReadiness

@Suite("Personal baseline")
struct BaselineTests {
    @Test func matchesTheWorkedExamples() throws {
        typealias SD = ReadinessConstants.PriorSD
        let rate = try #require(PersonalBaseline(values: Sample.sixty(Sample.heartRate), priorSD: SD.sleepingHeartRate))
        #expect(rate.count == 60 && rate.median == 54.5)
        #expect(isClose(rate.sd, 2.883) && isClose(rate.sdPredictive, 2.920))
        let hrv = try #require(PersonalBaseline(values: Sample.sixty(Sample.hrv).map { log($0) }, priorSD: SD.sparseHRV))
        #expect(isClose(hrv.median, 3.761) && isClose(hrv.sd, 0.181) && isClose(hrv.sdPredictive, 0.183))
        let breaths = try #require(PersonalBaseline(values: Sample.sixty(Sample.breaths), priorSD: SD.respiratoryRate))
        #expect(isClose(breaths.median, 14.75) && isClose(breaths.sd, 0.515) && isClose(breaths.sdPredictive, 0.522))
        let temperature = try #require(PersonalBaseline(values: Sample.sixty(Sample.temperature), priorSD: SD.wristTemperature))
        #expect(isClose(temperature.median, 35.4) && isClose(temperature.sd, 0.218) && isClose(temperature.sdPredictive, 0.221))
        let oxygen = try #require(PersonalBaseline(values: Sample.sixty(Sample.oxygen), priorSD: SD.oxygen))
        #expect(oxygen.median == 96 && isClose(oxygen.sd, 0.797) && isClose(oxygen.sdPredictive, 0.807))
    }

    @Test func fiveNights() throws {
        let hrv = try #require(PersonalBaseline(values: Sample.hrv.prefix(5).map { log($0) }, priorSD: 0.21))
        #expect(isClose(hrv.median, 3.738) && isClose(hrv.sd, 0.224) && isClose(hrv.sdPredictive, 0.257))
        let rate = try #require(PersonalBaseline(values: Array(Sample.heartRate.prefix(5)), priorSD: 2.5))
        #expect(rate.median == 55 && isClose(rate.sd, 2.630) && isClose(rate.sdPredictive, 3.015))
    }

    @Test func identicalNightsKeepASpread() throws {
        let flat = try #require(PersonalBaseline(values: Array(repeating: 55, count: 60), priorSD: 2.5))
        #expect(isClose(flat.sd, 2.5 * (14.0 / 74).squareRoot(), 1e-12))
        #expect(isClose(flat.sd, 1.09, 0.01))
        // Without a prior there is nothing to compare with, so there is no z instead of a division by zero.
        let bare = try #require(PersonalBaseline(values: [55, 55, 55]))
        #expect(bare.z(60) == nil && bare.weekZ([55, 56, 57]) == nil)
    }

    @Test func strangeInputGivesNothing() throws {
        #expect(PersonalBaseline(values: [], priorSD: 1) == nil)
        #expect(PersonalBaseline(values: [.nan, .infinity], priorSD: 1) == nil)
        #expect(PersonalBaseline(values: [1e308, -1e308, 5e307, 0], priorSD: 1) == nil)
        let one = try #require(PersonalBaseline(values: [50, .nan], priorSD: 2.5))
        #expect(one.count == 1 && one.z(.nan) == nil && one.z(50) == 0)
    }

    @Test func aWeekNeedsThreeValues() throws {
        let base = try #require(PersonalBaseline(values: Sample.sixty(Sample.heartRate), priorSD: 2.5))
        #expect(base.weekZ([54, 55]) == nil)
        #expect(base.mixedZ(60, week: [60, 55]) == base.z(60))
        let week = Array(Sample.heartRate.suffix(6)) + [60]
        #expect(isClose(base.z(60), 1.883) && isClose(base.weekZ(week), 0.743))
        #expect(isClose(base.mixedZ(60, week: week), 1.427))
    }

    @Test func shiftingEverythingChangesNothing() throws {
        let base = try #require(PersonalBaseline(values: Sample.sixty(Sample.heartRate), priorSD: 2.5))
        let moved = try #require(PersonalBaseline(values: Sample.sixty(Sample.heartRate).map { $0 + 10 }, priorSD: 2.5))
        #expect(isClose(moved.z(72), try #require(base.z(62)), 1e-9))
    }

    @Test func onlyTheSixtyDaysBeforeCount() throws {
        let day = Sample.day
        let base = try #require(PersonalBaseline.before(day, priorSD: 1) { $0 >= day ? 999 : $0 < day - 60 ? -999 : 50 })
        #expect(base.count == 60 && base.median == 50)
    }

    @Test func bandsUseTheShownNumber() {
        #expect(LevelBand(33.4) == .low && LevelBand(33.5) == .medium)
        #expect(LevelBand(66.4) == .medium && LevelBand(66.7) == .high)
        #expect(LevelBand(.nan) == .low && LevelBand(1e9) == .high)
    }
}

@Suite("RMSSD from heartbeats")
struct HeartbeatTests {
    /// Beats with these gaps in milliseconds between them.
    private func beats(_ intervals: [Double]) -> [Heartbeat] {
        var time = 0.0
        return [Heartbeat(time: 0)] + intervals.map { time += $0 / 1_000; return Heartbeat(time: time) }
    }

    @Test func dropsTheWrongBeat() {
        let result = HeartbeatVariability.differences(beats([1_000, 1_020, 990, 1_010, 1_400, 1_005, 1_000, 980]))
        #expect(result.used == 5 && result.possible == 7)
        #expect(isClose(result.rmssd, 20.616))
        #expect(HeartbeatVariability.rmssd(beats([1_000, 1_020, 990, 1_010, 1_400, 1_005, 1_000, 980])) == nil)
    }

    @Test func needsTwentyDifferences() {
        let zigzag = (0..<21).map { $0 % 2 == 0 ? 1_000.0 : 1_030.0 }
        #expect(isClose(HeartbeatVariability.rmssd(beats(zigzag)), 30, 1e-6))
        #expect(HeartbeatVariability.rmssd(beats(Array(zigzag.dropLast()))) == nil)
    }

    @Test func gapsBreakBothDifferences() {
        var list = beats((0..<40).map { $0 % 2 == 0 ? 1_000.0 : 1_030.0 })
        list[10].precededByGap = true
        #expect(HeartbeatVariability.differences(list).used == 37)
        #expect(isClose(HeartbeatVariability.rmssd(list), 30, 1e-6))
        for index in stride(from: 0, to: 40, by: 3) { list[index].precededByGap = true }
        #expect(HeartbeatVariability.rmssd(list) == nil)
    }

    @Test func survivesNonsense() {
        #expect(HeartbeatVariability.rmssd([]) == nil)
        #expect(HeartbeatVariability.rmssd([Heartbeat(time: 1)]) == nil)
        #expect(HeartbeatVariability.rmssd(Array(repeating: Heartbeat(time: 5), count: 50)) == nil)
        #expect(HeartbeatVariability.rmssd((0..<50).map { Heartbeat(time: $0 % 2 == 0 ? .nan : -Double($0)) }) == nil)
    }
}
