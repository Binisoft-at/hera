import Foundation
import Testing
@testable import HeraCore

@Suite("Reading a day ribbon")
struct RibbonReadingTests {
    /// Stress keeps its points in the middle of the quarter hour. The clock above the finger says when that quarter hour began.
    @Test func theClockIsTheBeginning() throws {
        let stress = DayRibbonTests.stress, lowest = try #require(stress.lowest), exact = try #require(DayRibbonTests.record.stress.lowest)
        #expect(stress.time(of: lowest) == ClockTime(exact.date, timeZone: stress.timeZone))
        let energy = DayRibbonTests.energy, now = try #require(energy.now)
        #expect(energy.time(of: now) == ClockTime(now.date, timeZone: energy.timeZone))
    }

    @Test func aLonelyValueIsADot() {
        func piece(_ from: Double, _ to: Double, _ isPhase: Bool = false) -> RibbonSeam.Piece { .init(from: from, to: to, isPhase: isPhase) }
        // Far from its neighbours it stays, one that touches a phase gives way, and a short stretch of time is no dot.
        #expect(RibbonSeam.trim([piece(0, 40), piece(60, 60), piece(80, 120)], gap: 5) == [0...40, 60...60, 80...120])
        #expect(RibbonSeam.trim([piece(0, 40, true), piece(42, 42), piece(60, 90)], gap: 5) == [0...40, nil, 60...90])
        #expect(RibbonSeam.trim([piece(0, 40), piece(60, 63), piece(80, 120)], gap: 5) == [0...40, nil, 80...120])
        #expect(RibbonSeam.trim([piece(60, 60, true)], gap: 5) == [60...60])
    }

    @Test func theAxisHasNoEmptyTop() {
        #expect(ChartData.withoutEmptyTop([0, 2_000, 4_000, 6_000], high: 3_500, minimumSpan: 1_000) == [0, 2_000, 4_000])
        // The highest value needs room for its label, and small changes keep their calm axis.
        #expect(ChartData.withoutEmptyTop([0, 2_000, 4_000, 6_000], high: 3_900, minimumSpan: 1_000).count == 4)
        #expect(ChartData.withoutEmptyTop([50, 55, 60, 65], high: 57, minimumSpan: 12).count == 4)
    }

    /// Two crowded symbols are the least important ones. Each has room once the others move a little too, also the last one before now.
    @Test func aFreePlaceIsUsed() {
        typealias Item = RibbonLane.Item
        let places = RibbonLane.place([Item(start: 0, width: 110, weight: 6), Item(start: 125, width: 9, weight: 1), Item(start: 152, width: 6, weight: 4), Item(start: 168, width: 12, weight: 5),
                                       Item(start: 194, width: 6, weight: 4), Item(start: 210, width: 9, weight: 2)], in: 400, minimum: 22)
        #expect(places.map { $0 != nil } == [true, true, true, true, true, true])
        for (a, b) in zip(places.compactMap { $0 }, places.compactMap { $0 }.dropFirst()) { #expect(b.lowerBound - a.upperBound >= 2.99) }
    }

    @Test func symbolsOnlyMoveForTheirNeighbours() {
        typealias Item = RibbonLane.Item
        let places = RibbonLane.place([Item(start: 95, width: 10, weight: 5), Item(start: 110, width: 10, weight: 4), Item(start: 160, width: 10, weight: 1)], in: 300, minimum: 22)
        // The first two share the way, and the third stays over the middle of its phase.
        #expect(places == [84...106, 109...131, 154...176])
    }

    /// Checked against the plain question whether there is any place at all: from left to right, each as far left as it may stand.
    @Test func aSymbolIsOnlyMissingWithoutRoom() {
        var seed: UInt64 = 20_261_224
        func dice(_ range: ClosedRange<Double>) -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return range.lowerBound + Double(seed >> 33) / Double(1 << 31) * (range.upperBound - range.lowerBound)
        }
        let width = 300.0, minimum = 22.0, gap = 3.0, drift = 10.0
        var full = 0, crowded = 0
        for _ in 0..<3_000 {
            var items: [RibbonLane.Item] = []
            for _ in 0..<Int(dice(2...7)) { items.append(.init(start: dice(60...240), width: dice(2...34), weight: Int(dice(1...6)))) }
            items.sort { $0.start < $1.start }
            let sizes = items.map { max(minimum, $0.width) }
            let wanted = zip(items, sizes).map { item, size in min(max(0, item.start + item.width / 2 - size / 2), width - size) }
            func fits(_ kept: [Int], _ drift: Double) -> Bool {
                var end = -gap
                return kept.allSatisfy { index in
                    let left = max(end + gap, wanted[index] - drift)
                    end = left + sizes[index]
                    return left <= wanted[index] + drift && end <= width
                }
            }
            let all = Array(items.indices), hasRoom = fits(all, drift)
            // By a hair is neither yes nor no.
            guard fits(all, drift - 0.05) == hasRoom, fits(all, drift + 0.05) == hasRoom else { continue }
            let places = RibbonLane.place(items, in: width, minimum: minimum, gap: gap, drift: drift)
            if hasRoom { full += 1 } else { crowded += 1 }
            #expect(places.allSatisfy { $0 != nil } == hasRoom, "\(items)")
            // On a full day nobody stays away who would still have a place beside the others.
            let kept = all.filter { places[$0] != nil }
            for index in all where places[index] == nil { #expect(!fits((kept + [index]).sorted(), drift - 0.05), "\(items)") }
            for (place, want) in zip(places, wanted) {
                if let place { #expect(abs(place.lowerBound - want) <= drift + 0.02 && place.lowerBound >= -0.02 && place.upperBound <= width + 0.02) }
            }
            for (a, b) in zip(places.compactMap { $0 }, places.compactMap { $0 }.dropFirst()) { #expect(b.lowerBound - a.upperBound >= gap - 0.02) }
        }
        #expect(full > 300 && crowded > 300)
    }
}
