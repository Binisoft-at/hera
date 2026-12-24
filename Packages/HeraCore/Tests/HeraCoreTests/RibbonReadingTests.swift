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
}
