import Foundation
import HeraBase
import Testing
@testable import HeraLabs

/// All dates in these tests are made up.
let today = DayKey(year: 2031, month: 4, day: 1)
let sampleDay = DayKey(year: 2031, month: 3, day: 14)

func person(_ sex: BiologicalSex? = .male, age: Int? = 35, _ settings: LabSettings = LabSettings(), isPregnant: Bool = false) -> LabPerson {
    LabPerson(birthDay: age.map { DayKey(year: 2031 - $0, month: 1, day: 2) }, sex: sex, settings: settings, isPregnant: isPregnant)
}

func engine(_ sex: BiologicalSex? = .male, age: Int? = 35, _ settings: LabSettings = LabSettings(), isPregnant: Bool = false) -> LabStatusEngine {
    LabStatusEngine(person: person(sex, age: age, settings, isPregnant: isPregnant))
}

/// Ids in a fixed order, so that two runs give the same result.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var number: UInt32 = 0
    func next() -> UUID {
        lock.withLock {
            number += 1
            return UUID(uuidString: String(format: "00000000-0000-4000-8000-%012X", number)) ?? UUID()
        }
    }
}

func parser(_ sex: BiologicalSex? = .male, age: Int? = 35, today: DayKey = today) -> LabReportParser {
    let counter = Counter()
    return LabReportParser(person: person(sex, age: age), today: today, makeID: { counter.next() })
}

func reader(_ decimal: LabDecimalSign = .comma, sex: BiologicalSex? = .male) -> LabLineReader {
    LabLineReader(library: .shared, sex: sex, decimal: decimal, makeID: { UUID() })
}

/// A result as if it was printed in this unit.
func result(_ id: String, _ value: Double, _ unit: String, _ qualifier: LabQualifier? = nil, low: Double? = nil, high: Double? = nil,
            lowInclusive: Bool = true, highInclusive: Bool = true, issues: [LabIssue] = []) -> LabResult {
    let canonical = LabLibrary.shared.canonical(value, unit: unit, of: id)
    return LabResult(markerId: canonical?.markerId ?? id, printedName: id, printedValue: LabCSV.plain(value), value: value, qualifier: qualifier, unit: unit,
                     canonical: canonical?.value, low: low, high: high, lowInclusive: lowInclusive, highInclusive: highInclusive, issues: issues)
}

func report(_ results: [LabResult], day: DayKey = sampleDay, time: ClockTime? = nil, lab: String? = "Musterlabor", fasting: Bool? = nil) -> LabReport {
    LabReport(day: day, time: time, lab: lab, fasting: fasting, results: results)
}

func isClose(_ a: Double?, _ b: Double?, _ relative: Double = 1e-5) -> Bool {
    guard let a, let b else { return a == nil && b == nil }
    return abs(a - b) <= max(relative * max(abs(a), abs(b)), 1e-12)
}

/// The test vectors of the spec.
enum Fixture {
    static let all: [String: Any] = {
        guard let url = Bundle.module.url(forResource: "labs", withExtension: "json", subdirectory: "Fixtures"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }()

    static func list(_ name: String) -> [[String: Any]] { all[name] as? [[String: Any]] ?? [] }
}

extension [String: Any] {
    func number(_ key: String) -> Double? { (self[key] as? NSNumber)?.doubleValue }
    func text(_ key: String) -> String? { self[key] as? String }
    func texts(_ key: String) -> [String] { self[key] as? [String] ?? [] }
    func flag(_ key: String) -> Bool? { (self[key] as? NSNumber)?.boolValue }
}

/// A small random generator with a seed, so that a failure can be repeated.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &+ 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}
