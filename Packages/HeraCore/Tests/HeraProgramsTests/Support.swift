import Foundation
import HeraBase
import Testing
@testable import HeraPrograms

func read(_ rows: String...) -> HeraFileReading { HeraFileImporter.read(rows.joined(separator: "\n")) }

/// A program row and more rows below one header.
func program(_ header: String, _ rows: String..., sourceLocation: SourceLocation = #_sourceLocation) throws -> (Program, [FileProblem]) {
    let commas = String(repeating: ",", count: header.filter { $0 == "," }.count)
    let reading = HeraFileImporter.read((["type,key,\(header)", "program,p,P" + commas] + rows).joined(separator: "\n"))
    return (try #require(reading.file.programs.first, sourceLocation: sourceLocation), reading.problems)
}

func codes(_ problems: [FileProblem]) -> [FileProblem.Code] { problems.map(\.code) }

func german<T>(_ body: () throws -> T) rethrows -> T { try HeraLanguage.$forced.withValue(true) { try body() } }

func day(_ text: String) -> DayKey { DayKey(text) ?? DayKey(number: 0) }

/// Awake at 7:00, in bed at 23:00.
let usual = DayClock(wake: ClockTime(minutes: 420), bed: ClockTime(minutes: 1_380))

/// Numbers that look random and are the same in every run.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}
