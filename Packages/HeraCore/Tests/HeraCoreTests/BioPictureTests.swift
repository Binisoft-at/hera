import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraBio

@Suite("Ring and history of the Biological Age")
struct BioPictureTests {
    private static let monday = DayKey(year: 2026, month: 12, day: 14)

    private static func result(_ week: DayKey, age: Double?, own: Double = 40, half: Double = 3, updates: [BioUpdateReason] = []) -> BioAgeResult {
        var result = BioAgeEngine.evaluate(BioDisplayTests.inputs(), on: week)
        result.week = week
        result.heraAge = age
        result.delta = age.map { $0 - own }
        result.calendarAge = own
        result.halfWidth80 = half
        result.updates = updates
        return result
    }

    @Test("Twelve o'clock is the own age, back in time is younger")
    func angles() throws {
        let ring = try #require(AgeRing(value: -6, low: -9.4, high: -2.6))
        #expect(ring.reach == 10 && ring.sideYears == 5 && ring.isYounger)
        #expect(ring.degrees(0) == 0 && ring.degrees(-5) == -90 && ring.degrees(5) == 90 && ring.degrees(-50) == -174 && ring.degrees(.nan) == 0)
        #expect(ring.bands == [AgeRing.Band(isYounger: true, start: 0, end: -2.6, startStrength: 1, endStrength: 1),
                               AgeRing.Band(isYounger: true, start: -2.6, end: -9.4, startStrength: 1, endStrength: AgeRing.paleStrength)])
        // Dots only where nothing else is.
        #expect(ring.freeYears == Array(1...9))
    }

    @Test("A range around the own age shows both sides")
    func bothSides() throws {
        let older = try #require(AgeRing(value: 0.4, low: -3.2, high: 4))
        #expect(older.bands.map(\.isYounger) == [false, true] && older.bands.map(\.end) == [4, -3.2] && older.bands.allSatisfy { $0.start == 0 })
        let younger = try #require(AgeRing(value: -2, low: -5, high: 1))
        #expect(younger.bands.map(\.isYounger) == [true, false] && younger.bands.map(\.end) == [-5, 1])
        // Exactly the own age, without any range: only the marker.
        #expect(try #require(AgeRing(value: 0, low: 0, high: 0)).bands.isEmpty)
    }

    @Test("Large differences get a wider ring, and its ends never meet")
    func wideRing() throws {
        let ring = try #require(AgeRing(value: 15, low: 9, high: 21))
        #expect(ring.reach == 20 && ring.sideYears == 10 && ring.degrees(ring.value) == 135 && ring.degrees(ring.high) == 174)
        #expect(AgeRing(value: 9.6, low: 9.6, high: 9.6)?.reach == 20 && AgeRing(value: 1, low: 2, high: 3) == nil && AgeRing(value: .nan, low: 0, high: 1) == nil)
    }

    @Test("The ring follows the number on the page, also at the lowest value")
    func floor() throws {
        var result = Self.result(Self.monday, age: 18, own: 21, half: 3)
        result.delta = -6
        let ring = try #require(AgeRing(result))
        #expect(ring.value == -3 && ring.low == -3 && ring.high == 0)
        #expect(AgeRing(Self.result(Self.monday, age: nil)) == nil)
    }

    @Test("Two lines that cross become two stretches that meet there")
    func crossing() throws {
        let trend = BioTrend.make([Self.result(Self.monday - 14, age: 39), Self.result(Self.monday - 7, age: 39), Self.result(Self.monday, age: 41)],
                                  range: .quarter, end: Self.monday + 3)
        #expect(trend.stretches.map(\.isYounger) == [true, false] && trend.stretches.map(\.corners.count) == [3, 2])
        let meeting = try #require(trend.stretches.first?.corners.last)
        #expect(meeting == trend.stretches.last?.corners.first && meeting.age == 40 && meeting.day == Double((Self.monday - 7).number) + 3.5)
        #expect(trend.change == 2 && trend.nearest(to: Self.monday - 6)?.week == Self.monday - 7)
        #expect(BioTrend.axis(low: 30.5, high: 36.6) == [30, 33, 36, 39] && BioTrend.axis(low: 40, high: 40) == [40, 42, 44, 46])
        #expect(BioTrend.axis(low: 35.9, high: 42.1) == [32, 36, 40, 44])
        #expect(trend.axis.count == 4 && trend.axis.allSatisfy { $0 == $0.rounded() } && trend.axis[0] <= 39 && trend.axis[3] >= 41)
        #expect(trend.ownLine.count == 2 && abs(trend.ownLine[1].own - trend.ownLine[0].own - 91 / 365.2425) < 1e-9)
    }

    @Test("Weeks without a number break the line, and an empty history stays empty")
    func gaps() {
        let trend = BioTrend.make([Self.result(Self.monday - 70, age: 38), Self.result(Self.monday - 63, age: 38), Self.result(Self.monday - 56, age: nil),
                                   Self.result(Self.monday, age: 37)], range: .all, end: Self.monday)
        #expect(trend.stretches.map(\.corners.count) == [2, 1] && trend.from == Self.monday - 70 && trend.points.count == 3)
        let empty = BioTrend.make([], range: .half, end: Self.monday)
        #expect(empty.points.isEmpty && empty.stretches.isEmpty && empty.ownLine.isEmpty && empty.change == nil && empty.events.isEmpty)
        #expect(BioTrend.make([Self.result(Self.monday, age: 37)], range: .all, end: Self.monday).from == Self.monday - 27)
    }

    @Test("Symbols above the line keep their distance, the newest stay")
    func events() {
        let results = (0..<12).map { Self.result(Self.monday - 7 * (11 - $0), age: 38, updates: $0 % 2 == 0 || $0 == 11 ? [.blood] : []) }
        let trend = BioTrend.make(results, range: .quarter, end: Self.monday)
        #expect(trend.events.count == BioTrend.mostEvents && trend.events.last?.day == Self.monday)
        for (a, b) in zip(trend.events, trend.events.dropFirst()) { #expect(Double(b.day - a.day) >= 91 * 0.08) }
    }

    @Test("The change since last week in few words")
    func change() {
        let before = Self.result(Self.monday - 7, age: 37), now = Self.result(Self.monday, age: 36.6), same = Self.result(Self.monday, age: 37.02)
        HeraLanguage.$forced.withValue(true) {
            #expect(now.changeText(since: before) == "−0,4 seit letzter Woche" && same.changeText(since: before) == "Wie letzte Woche")
            #expect(same.changeText(since: Self.result(Self.monday - 21, age: 37)) == "Wie am 23. November")
        }
        #expect(same.changeText(since: before) == "Same as last week" && now.changeText(since: Self.result(Self.monday - 7, age: nil)) == nil)
    }
}
