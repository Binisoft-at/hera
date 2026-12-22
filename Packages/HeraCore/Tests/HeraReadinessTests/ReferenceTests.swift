import Foundation
import HeraBase
import Testing
@testable import HeraReadiness

/// Compares the engines with a second implementation in another language (Fixtures/reference.py) on made-up data
/// with gaps: 130 nights, 60 stress values and 12 days of Energy.
@Suite("Second implementation")
struct ReferenceTests {
    private struct File: Decodable {
        struct Night: Decodable {
            var hr, hrv, rr, temp, spo2, sleep, check: Double?
            var readings: Int
            var spread: Double
        }
        struct Recovery: Decodable {
            var score, low, high, certainty: Double
            var parts: [String: Double]
        }
        struct Stress: Decodable {
            struct Reference: Decodable { var hr, hrSD, hrv, hrvSD: Double }
            struct Point: Decodable { var hr: Double; var hrv: Double?; var value: Double }
            var reference: Reference
            var points: [Point]
        }
        struct Energy: Decodable {
            struct Bin: Decodable { var kind: String; var s: Double?; var strain, focus, mindful: Double }
            var debt, end, hoursAwake: Double
            var bins: [Bin]
            var values: [Double]
            var flows: [String: Double]
        }
        var nights: [Night?]
        var recovery: [Recovery?]
        var body: [Double?]
        var stress: Stress
        var energy: [Energy]
    }

    private let file: File
    private let first = DayKey(year: 2026, month: 8, day: 1)

    init() throws {
        let url = try #require(Bundle.module.url(forResource: "Fixtures/reference", withExtension: "json"))
        file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
    }

    private var nights: [DayKey: NightSignals] {
        var result: [DayKey: NightSignals] = [:]
        for (index, night) in file.nights.enumerated() {
            guard let night else { continue }
            let day = first + index
            result[day] = NightSignals(
                day: day, asleepMinutes: 440,
                hrv: night.hrv.map { [NightHRV(kind: .sdnn, lnMedian: $0, readings: night.readings, lnSpread: night.readings >= 3 ? night.spread : nil)] } ?? [],
                sleepingHeartRate: night.hr, respiratoryRate: night.rr, oxygen: night.spo2, wristTemperature: night.temp)
        }
        return result
    }

    @Test func recoveryOf130Nights() throws {
        let nights = nights
        var scores: [DayKey: Double] = [:], answers: [DayKey: CheckIn] = [:]
        for (index, night) in file.nights.enumerated() {
            scores[first + index] = night?.sleep
            // The fixture's check-ins are thirds; three whole answers with that mean give the same number.
            answers[first + index] = night?.check.map(Self.answers)
        }
        var compared = 0
        for (index, expected) in file.recovery.enumerated() {
            let day = first + index
            let result = RecoveryEngine.day(day, nights: nights, sleepScores: scores, checkIns: answers)
            guard let expected else {
                #expect(result.score.value == nil, "\(day)")
                continue
            }
            compared += 1
            #expect(isClose(result.score.value, expected.score, 1e-6) && isClose(result.score.low, expected.low, 1e-6), "\(day)")
            #expect(isClose(result.score.high, expected.high, 1e-6) && isClose(result.certainty, expected.certainty, 1e-9), "\(day)")
        }
        #expect(compared > 100)
    }

    private static func answers(_ mean: Double) -> CheckIn {
        let sum = Int((mean * 3).rounded()), low = sum / 3, rest = sum % 3
        return CheckIn(energy: low + (rest > 0 ? 1 : 0), body: low + (rest > 1 ? 1 : 0), mood: low)
    }

    @Test func bodySignalIndex() {
        let nights = nights
        for (index, expected) in file.body.enumerated() {
            let night = BodySignalMonitor.night(first + index, nights: nights)
            if let expected { #expect(isClose(night?.index, expected, 1e-7), "\(index)") } else { #expect(night == nil, "\(index)") }
        }
    }

    @Test func stressValues() {
        let r = file.stress.reference
        let reference = StressReference(days: 30, heartRate: r.hr, heartRateSD: r.hrSD, hrvKind: .sdnn, hrvDays: 30, hrv: r.hrv, hrvSD: r.hrvSD)
        for point in file.stress.points {
            let result = StressEngine.arousal(heartRate: point.hr, hrv: point.hrv, reference: reference)
            #expect(isClose(result?.value, point.value, 1e-9))
            #expect(isClose(result.map { $0.fromHeartRate + $0.fromHRV }, point.value - 25, 1e-9))
        }
    }

    @Test func twelveDaysOfEnergy() throws {
        var state = EnergyState()
        for (index, day) in file.energy.enumerated() {
            var flows = EnergyFlows()
            for (position, bin) in day.bins.enumerated() {
                let kind = try #require(StressBin.Kind(rawValue: bin.kind))
                EnergyEngine.step(&state, flows: &flows, bin: StressBin(start: Date(timeIntervalSince1970: 0), kind: kind, mindfulMinutes: bin.mindful, value: bin.s),
                                  strain: bin.strain, focus: bin.focus, debt: day.debt)
                #expect(isClose(state.value, day.values[position], 1e-6), "day \(index), bin \(position)")
            }
            #expect(isClose(state.hoursAwake, day.hoursAwake, 1e-9))
            for id in EnergyDriver.allCases {
                #expect(isClose(abs(flows.effect(id)), try #require(day.flows[id.rawValue]), 1e-6), "\(id)")
            }
        }
    }
}
