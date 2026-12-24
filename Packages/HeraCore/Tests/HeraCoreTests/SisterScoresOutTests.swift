import Foundation
import Testing
@testable import HeraCore

/// What Hera tells George and Nina.
@Suite("Hera's file for the sister apps")
struct SisterScoresOutTests {
    private static let now = DayCalculatorTests.now, zone = DayCalculatorTests.zone
    private static var today: DayKey { DayCalculatorTests.today }

    private func folder(_ apps: [String] = ["George"]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for app in apps + ["Hera"] { try FileManager.default.createDirectory(at: url.appendingPathComponent(app), withIntermediateDirectories: true) }
        return url
    }

    private func write(_ days: [HeraScoresFile.Day], _ group: URL, now: Date = now) throws -> Bool {
        try SisterScoresOut.write(days, appVersion: "9.9", in: group, now: now, timeZone: Self.zone)
    }

    private func read(_ group: URL) throws -> HeraScoresRead { try HeraScoresReader.read(Data(contentsOf: HeraScores.fileURL(groupFolder: group))).get() }

    @Test("Fourteen days, whole numbers, and nothing Hera doesn't know")
    func days() async throws {
        let demo = DemoHealth(count: 30, now: Self.now, timeZone: Self.zone), calculator = DayCalculator(store: MemoryDayStore(days: demo.days))
        let result = try await calculator.run(from: nil, inputs: DayCalculatorTests.inputs(demo)), days = SisterScoresOut.days(result.records, today: Self.today)
        #expect(days.count == 14 && days.last?.day == Self.today.text && days.map(\.day) == days.map(\.day).sorted())
        for day in days {
            let record = try #require(result.records.first { $0.day.text == day.day })
            for (kind, value) in [(ScoreKind.sleep, day.sleep), (.recovery, day.recovery), (.strain, day.strain), (.stress, day.stress), (.nutrition, day.nutrition)] {
                #expect(value == (record.result(kind).state.hasNumber ? record.result(kind).value.map { Int($0.rounded()) } : nil), "\(kind)")
            }
            #expect((day.strainLow == nil) == (day.strainHigh == nil) && day == day.normalized)
        }
        // The Health Score has their scores in it, so it must never go back to them.
        let text = try String(decoding: HeraScores.encode(HeraScoresFile(appVersion: "1", generatedAt: "", timeZone: "", days: days)), as: UTF8.self)
        #expect(!text.lowercased().contains("health") && !text.contains("soul") && !text.contains("mind"))
    }

    @Test("On sick and rest days the range begins at zero")
    func quiet() async throws {
        let demo = DemoHealth(count: 30, now: Self.now, timeZone: Self.zone)
        var inputs = DayCalculatorTests.inputs(demo)
        inputs.modes = [Self.today: .sick, Self.today - 1: .rest, Self.today - 2: .travel]
        let result = try await DayCalculator(store: MemoryDayStore(days: demo.days)).run(from: nil, inputs: inputs), days = SisterScoresOut.days(result.records, today: Self.today).suffix(3)
        #expect(days.map(\.mode) == [.travel, .rest, .sick])
        #expect(days.dropFirst().allSatisfy { $0.strainLow == 0 && $0.strainHigh != nil })
    }

    @Test("Written once, again only when something changed, and gone with its readers")
    func writing() throws {
        let group = try folder(), day = HeraScoresFile.Day(day: Self.today.text, recovery: 64, sleep: 78)
        defer { try? FileManager.default.removeItem(at: group) }
        #expect(try write([day], group))
        #expect(try write([day], group) == false)
        #expect(try write([day], group, now: Self.now.addingTimeInterval(60)) == false)
        #expect(try read(group).file.days == [day] && read(group).skipped.isEmpty)
        var changed = day
        changed.recovery = 65
        #expect(try write([changed], group))
        try FileManager.default.removeItem(at: group.appendingPathComponent("George"))
        #expect(try write([changed], group))
        #expect(!FileManager.default.fileExists(atPath: HeraScores.fileURL(groupFolder: group).path))
        #expect(try write([changed], group) == false)
        #expect(!SisterScoresOut.remove(in: group))
    }

    @Test("George's sample file reads without a problem")
    func fixture() throws {
        let read = try HeraScoresReader.read(Data(contentsOf: SisterScoreTests.fixtures.appending(path: "scores.json"))).get()
        #expect(read.skipped.isEmpty && read.file.source == "hera" && read.file.days.count <= HeraScores.keepDays && read.file == read.file.trimmed(today: read.file.days.last?.day ?? ""))
    }
}
