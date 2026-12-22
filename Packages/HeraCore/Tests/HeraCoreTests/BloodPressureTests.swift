import HeraBase
import HeraBio
import HeraGuide
import Testing
@testable import HeraCore

@Suite("Blood pressure levels")
struct BloodPressureTests {
    private let today = DayKey(number: 20_000)

    private func summary(_ readings: [Int: (Double, Double?)], on age: Int = 0) -> BloodPressureSummary? {
        let upper = MetricSeries(Dictionary(uniqueKeysWithValues: readings.map { (today - $0.key, $0.value.0) }))
        let lower = MetricSeries(Dictionary(uniqueKeysWithValues: readings.compactMap { reading in reading.value.1.map { (today - reading.key, $0) } }))
        return BloodPressureSummary(upper: upper, lower: lower, on: today - age)
    }

    @Test("The home limits of the guideline, the higher number decides", arguments: [
        (119.0, 69.0, BloodPressureLevel.notElevated), (120, 69, .elevated), (119, 70, .elevated), (134, 84, .elevated), (135, 60, .high), (110, 85, .high), (134.5, 80, .elevated),
    ])
    func limits(_ upper: Double, _ lower: Double, _ level: BloodPressureLevel) {
        #expect(BloodPressureLevel(upper: upper, lower: lower) == level)
    }

    @Test("Never a level for one reading, and the number of days is said")
    func several() throws {
        let one = try #require(summary([0: (150, 95)]))
        #expect(one.level == nil && one.levelText == nil && one.basis.contains("So far: 1") && one.latestText == "150/95")
        #expect(summary([0: (150, 95), 3: (150, 95)])?.level == nil)
        let five = try #require(summary([0: (150, 95), 3: (124, 78), 5: (126, 79), 9: (125, 80), 12: (122, 76)]))
        #expect(five.level == .elevated && five.medianText == "125/79" && five.levelText == "Elevated, over 5 days")
        #expect(five.latestText == "150/95" && five.basis.contains("5 days"))
    }

    @Test("Old readings get no level, very old ones nothing at all")
    func old() {
        let readings: [Int: (Double, Double?)] = [100: (140, 90), 101: (140, 90), 102: (140, 90)]
        #expect(summary(readings)?.level == nil && summary(readings)?.basis.contains("3 months old") == true)
        #expect(summary(readings, on: 99)?.level == .high)
        #expect(summary([400: (140, 90)]) == nil && summary([:]) == nil)
        #expect(summary([2: (150, 112)])?.isVeryHigh == true && summary([2: (185, 95)])?.isVeryHigh == true && summary([14: (185, 95)])?.isVeryHigh == false && summary([2: (150, 95)])?.isVeryHigh == false)
    }

    @Test("The text about a very high one stays as long as in Biology, and goes by the printed number")
    func urgent() throws {
        #expect(today.weekday == 5)
        for age in 0...20 {
            let reading = BioPressureReading(day: today - age, systolic: 185, diastolic: 95)
            // Until the Sunday after the week of the reading.
            #expect(reading.isUrgent(on: today) == (age <= 11), "\(age)")
            #expect(summary([age: (185, 95)])?.isVeryHigh == reading.isUrgent(on: today), "\(age)")
        }
        let printed: [(Double, Double?, Bool)] = [(179.6, 80, true), (179.4, 80, false), (150, 109.6, true), (150, 109.4, false), (150, nil, false)]
        for (upper, lower, isHigh) in printed {
            let pressure = try #require(summary([0: (upper, lower)]))
            #expect(pressure.isVeryHigh == isHigh, "\(pressure.latestText)")
        }
    }

    @Test("Without the lower number the upper one decides alone")
    func upperOnly() {
        let pressure = summary([1: (118, nil), 2: (117, nil), 3: (119, nil)])
        #expect(pressure?.level == .notElevated && pressure?.medianText == "118" && pressure?.lower == nil)
    }

    @Test("The same middle value as in Biological Age")
    func median() {
        let readings: [Int: (Double, Double?)] = [2: (131, 82), 20: (127, 80), 40: (135, 86), 70: (129, 81)]
        let bio = BioDailySeries.bloodPressure(readings.map { BioPressureReading(day: today - $0.key, systolic: $0.value.0, diastolic: $0.value.1) }, endingOn: today)
        #expect(summary(readings)?.median == bio)
    }

    @Test("One set of words for the level, the scale and the list")
    func words() {
        #expect(StatusTopic.bloodPressure.words.map(\.word.text) == BloodPressureLevel.allCases.map(\.title))
        for metric in [MetricID.systolic, .diastolic] {
            let scale = MetricScale.bloodPressure(metric)
            #expect(scale?.zones.map(\.title) == BloodPressureLevel.allCases.map(\.title))
            #expect(StatusTopic.topic(for: metric) == .bloodPressure)
        }
        #expect(MetricScale.bloodPressure(.systolic)?.zone(at: 134)?.title == "Elevated" && MetricScale.bloodPressure(.systolic)?.zone(at: 135)?.title == "High")
        #expect(MetricScale.bloodPressure(.weight) == nil && MetricScale.of(.systolic) == nil)
        #expect(StatusTopic.bloodPressure.words[1].range?.text.contains("134") == true && StatusTopic.bloodPressure.words[2].range?.text.contains("135") == true)
    }
}
