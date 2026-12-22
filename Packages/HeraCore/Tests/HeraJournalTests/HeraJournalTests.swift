import Foundation
import HeraBase
import Testing
@testable import HeraJournal

/// Made-up data shared by the suites.
enum Demo {
    static let vienna = TimeZone(identifier: "Europe/Vienna")!
    /// A Monday, so that day i has the weekend flag of spec 05, section 11.4: i mod 7 in {4, 5}.
    static let monday = DayKey("2026-09-07")!
    static let now = Date(timeIntervalSince1970: 1_790_000_000)

    // Golden test of spec 05, section 11.4.
    static let x: [Double] = [0,0,1,0,1,1,0,1,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,1,1,1,0,0,0,0,0,0,1,1,0,0,0,1,0,1,0,0,0,1,1,1,0,0,0,0,0,1,1,0,1,0,1]
    static let strain: [Double] = [40,32,33,36,40,55,65,58,69,32,52,52,66,45,39,40,33,35,40,38,58,53,51,32,53,66,60,41,39,41,58,31,30,47,68,49,53,70,42,36,40,43,63,65,32,56,57,45,35,64,51,66,49,48,34,63,35,59,39,30]
    static let y: [Double] = [60,71,67,53,58,39,47,43,57,54,53,58,61,59,51,68,73,62,57,54,50,70,53,67,63,66,45,59,63,66,70,56,62,56,59,60,61,64,68,65,43,47,38,53,61,51,42,37,57,69,63,50,58,50,60,51,62,44,51,41]

    /// Recovery on day 0 is 62, then y: the value after day i belongs to day i + 1.
    static var recovery: [DayKey: Double] {
        var result = [monday: 62.0]
        for (index, value) in y.enumerated() { result[monday + index + 1] = value }
        return result
    }

    static func series(_ values: [Double], from day: DayKey = monday) -> [DayKey: Double] {
        Dictionary(uniqueKeysWithValues: values.enumerated().map { (day + $0.offset, $0.element) })
    }

    static func answers(_ id: String, _ values: [JournalValue?], from day: DayKey = monday, source: JournalSource = .manual) -> [JournalAnswer] {
        values.enumerated().compactMap { index, value in
            value.map { JournalAnswer(day: day + index, factorID: id, value: $0, source: source, changedAt: now) }
        }
    }

    static func yesNo(_ values: [Double]) -> [JournalValue?] { values.map { $0 > 0 ? .yes : .no } }

    static func toggle(_ id: String = "custom.test", not excluded: [MetricID] = [], movement: Bool = false) -> JournalFactor {
        JournalFactor(id: id, title: LocalText("Test", "Test"), excludedOutcomes: excluded, isMovement: movement)
    }

    /// The golden journal as an engine request.
    static func golden(_ factor: JournalFactor = toggle(), extra: [JournalAnswer] = [], outcomes: [MetricID] = [.recovery]) -> InsightRequest {
        InsightRequest(today: monday + 60, factors: [factor], answers: JournalBook(answers(factor.id, yesNo(x)) + extra),
                       values: [.recovery: recovery, .strain: series(strain)], outcomes: outcomes)
    }
}

/// Normal noise from a fixed seed.
struct Noise {
    private var generator: SeededGenerator
    init(_ seed: UInt64) { generator = SeededGenerator(seed: seed) }

    mutating func uniform() -> Double { Double(generator.next() >> 11) / 9_007_199_254_740_992 }
    mutating func normal() -> Double {
        (-2 * log(max(uniform(), 1e-300))).squareRoot() * cos(2 * .pi * uniform())
    }
}

func inGerman<T>(_ work: () throws -> T) rethrows -> T { try HeraLanguage.$forced.withValue(true, operation: work) }
func inEnglish<T>(_ work: () throws -> T) rethrows -> T { try HeraLanguage.$forced.withValue(false, operation: work) }

func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.00006) -> Bool { a.map { abs($0 - b) <= tolerance } ?? false }
