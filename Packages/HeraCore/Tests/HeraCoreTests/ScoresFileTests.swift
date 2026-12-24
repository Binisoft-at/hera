import Foundation
import HeraBase
import HeraLabs
import Testing
@testable import HeraCore

/// `Hera/sisters/scores.json` for somebody with everything: written, and read again with the reader George gave Hera.
@Suite("What George and Nina can read about somebody with everything")
struct ScoresFileTests {
    private static let now = DemoPersonTests.now, zone = DemoPersonTests.zone

    private func written() async throws -> (data: Data, result: CalculationResult, world: DemoWorld) {
        let (world, result, _) = try await DemoPersonTests.calculated(count: 60), group = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: group) }
        for app in ["George", "Nina"] { try FileManager.default.createDirectory(at: group.appendingPathComponent(app), withIntermediateDirectories: true) }
        var protected: [URL] = []
        #expect(try SisterScoresOut.write(SisterScoresOut.days(result.records, today: DemoPersonTests.today), appVersion: "1.0.0 (9)", in: group, now: Self.now, timeZone: Self.zone) { protected.append($0) })
        let url = HeraScores.fileURL(groupFolder: group)
        #expect(url.path.hasSuffix("/Hera/sisters/scores.json") && protected == [url])
        return (try Data(contentsOf: url), result, world)
    }

    @Test("Read back, every number is the one of the day")
    func readBack() async throws {
        let (data, result, _) = try await written(), read = try HeraScoresReader.read(data).get()
        #expect(read.skipped.isEmpty && read.file.source == "hera" && read.file.appVersion == "1.0.0 (9)" && read.file.timeZone == Self.zone.identifier && read.file.days.count == HeraScores.keepDays)
        #expect(try read.file.encoded() == data, "George's format writes the same bytes again")
        let records = Dictionary(uniqueKeysWithValues: result.records.map { ($0.day.text, $0) })
        for day in read.file.days {
            let record = try #require(records[day.day])
            func rounded(_ kind: ScoreKind) -> Int? { record.result(kind).state.hasNumber ? record.result(kind).value.map { Int($0.rounded()) } : nil }
            #expect(day.sleep == rounded(.sleep) && day.recovery == rounded(.recovery) && day.stress == rounded(.stress) && day.energy == rounded(.energy) && day.strain == rounded(.strain)
                    && day.nutrition == rounded(.nutrition), "\(day.day)")
            #expect(day.sleepMin == record.night.map { Int($0.asleepMinutes.rounded()) } && day.hrvMs == record[.hrv].map { Int($0.rounded()) } && day.restingHR == record[.restingHeartRate].map { Int($0.rounded()) })
        }
        #expect(read.file.days.last?.recovery != nil && read.file.days.last?.sleep != nil && read.file.days.last?.mood != nil)
    }

    @Test("Nothing in it but what George's format names: no Health Score, no lab value, no answer")
    func nothingElse() async throws {
        let (data, result, world) = try await written()
        let file = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]), days = try #require(file["days"] as? [[String: Any]])
        #expect(Set(file.keys).isSubset(of: ["v", "source", "app", "appVersion", "generatedAt", "timeZone", "days"]), "\(file.keys.sorted())")
        let allowed: Set = ["day", "recovery", "sleep", "stress", "energy", "strain", "nutrition", "mood", "sleepMin", "hrvMs", "restingHR", "strainLow", "strainHigh", "mode"]
        for day in days { #expect(Set(day.keys).isSubset(of: allowed), "\(day.keys.sorted())") }
        // This person has all of it, so it could have been in there.
        #expect(result.health.today?.value != nil && !world.reports.isEmpty && !world.answers.isEmpty)
        let text = String(decoding: data, as: UTF8.self).lowercased()
        let never = ["health", "body", "mind", "soul", "fitness", "maria", "biolog", "goal", "step", "alcohol", "weight", "alex", "ferritin"] + Set(world.reports.flatMap(\.results).compactMap { $0.markerId?.lowercased() })
        for word in never { #expect(!text.contains("\"\(word)"), "\(word)") }
    }

    @Test("Another Health Score changes nothing in the file")
    func noCircle() async throws {
        let with = try await DemoPersonTests.calculated(count: 60).result.records, without = try await DemoPersonTests.calculated(count: 60, withSisters: false).result.records
        var (a, b) = (SisterScoresOut.days(with, today: DemoPersonTests.today), SisterScoresOut.days(without, today: DemoPersonTests.today))
        // Only Nina's own number comes back to her app and to George, never Maria's or his.
        #expect(a != b)
        for index in a.indices { a[index].nutrition = nil }
        for index in b.indices { b[index].nutrition = nil }
        #expect(a == b)
    }
}
