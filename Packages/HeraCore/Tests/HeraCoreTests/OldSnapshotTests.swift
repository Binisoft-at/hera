import Foundation
import HeraBase
import Testing
@testable import HeraCore

/// The iPhone, the watch and the widgets get this version one after the other. For a while one of them writes what the other one's version
/// doesn't know.
@Suite("Snapshots between two versions")
struct OldSnapshotTests {
    /// The type of version 1.0.0 (8) as its synthesized `Codable` reads it: a field without a question mark has to be there.
    struct Before: Codable, Equatable {
        struct Reason: Codable, Equatable { var id, title, detail: String; var effect: Double }
        struct Score: Codable, Equatable { var result: ScoreResult; var word: String; var reasons: [Reason] }
        struct CurvePoint: Codable, Equatable { var date: Date; var value: Double; var isForecast: Bool }
        struct Question: Codable, Equatable { var id, title, symbol: String; var step, start: Double?; var unit: String; var answer: Double? }
        struct PlanItem: Codable, Equatable { var program, key, title, symbol: String; var time: Date?; var minutes: Double?; var isDone: Bool }

        var version: Int
        var day: DayKey
        var updatedAt: Date
        var isGerman: Bool
        var scores: [Score]
        var strainTarget: ClosedRange<Double>?
        var headline, insight: String
        var energy: [CurvePoint]
        var questions: [Question]
        var questionsDay: DayKey?
        var plan: [PlanItem]
        var bedtime: Date?
        var presenceRaw: String?
    }

    private static let now = OldFilesTests.now

    /// As the file of the widgets is written and read (`SnapshotFile` of the shared kit).
    private static let file: (encoder: JSONEncoder, decoder: JSONDecoder) = {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        return (encoder, decoder)
    }()

    private static func new() async throws -> HeraSnapshot {
        let (world, result, _) = try await DemoPersonTests.calculated(count: 60), record = try #require(result.records.last)
        var moment = HeraMoment(record: record, series: result.series, profile: world.person.profile, bedtime: result.tonight.bedtime, caffeine: result.tonight.caffeine,
                                forecast: result.tonight.forecast, questions: HeraSnapshot.sample(now: now).questions, questionsDay: record.day, now: now, timeZone: OldFilesTests.zone)
        moment.health = result.health
        moment.readAt = now
        return moment.snapshot(persona: .hera(), presence: .full)
    }

    @Test("From the iPhone before to the new watch")
    func toWatch() throws {
        let data = try OldFilesTests.file("snapshot.json"), old = try JSONDecoder().decode(Before.self, from: data)
        let snapshot = try #require(HeraSnapshot(message: ["snapshot": data]))
        #expect(snapshot.day == old.day && snapshot.updatedAt == old.updatedAt && snapshot.scores.map(\.result) == old.scores.map(\.result) && snapshot.energy.count == old.energy.count)
        #expect(snapshot.headline == old.headline && snapshot.strainTarget == old.strainTarget && snapshot.bedtime == old.bedtime && snapshot.presence == .full && snapshot.plan.count == 3)
        #expect(snapshot.questions.first?.id == "alcohol" && snapshot.questionsDay == old.questionsDay)
        #expect(snapshot.health == nil && snapshot.phases == nil && snapshot.readAt == nil && snapshot.nightEnd == nil && snapshot.settlesAt == nil && snapshot.isFromWatch == nil)
        // The page of the watch still has its line, only in one piece.
        let ribbon = DayRibbon(snapshot: snapshot, now: Self.now)
        #expect(!ribbon.isEmpty && ribbon.phases.isEmpty)
        // Nothing gets lost when it goes on from there.
        #expect(try JSONDecoder().decode(Before.self, from: JSONEncoder().encode(snapshot)) == old)
    }

    @Test("Next to a night the watch has calculated itself")
    func nextToOwn() async throws {
        let old = try #require(HeraSnapshot(message: ["snapshot": try OldFilesTests.file("snapshot.json")]))
        var own = try await Self.new()
        own.isFromWatch = true
        own.health = nil
        let merged = try #require(HeraSnapshot.merged(own: own, phone: old))
        #expect(merged.day == old.day && merged.health == nil && merged.questions == old.questions && merged.plan == old.plan)
        #expect(HeraSnapshot.merged(own: nil, phone: old) == old)
    }

    @Test("From the app before to the new widgets")
    func toWidgets() throws {
        let data = try OldFilesTests.file("snapshot-widgets.json"), snapshot = try Self.file.decoder.decode(HeraSnapshot.self, from: data)
        #expect(snapshot.scores.count == ScoreKind.allCases.count && snapshot.energy.count > 20 && snapshot.health == nil && snapshot.questions.isEmpty)
        let evening = Self.now + 600
        #expect(snapshot.result(.recovery, at: evening).value != nil || !snapshot.isCurrent(at: evening), "the clock of the test machine can be on another day")
        #expect(snapshot.looksLike(snapshot.forWidgets))
    }

    @Test("From the new iPhone to a watch and widgets of the version before")
    func toBefore() async throws {
        let new = try await Self.new()
        #expect(new.health != nil && new.phases?.isEmpty == false && new.readAt != nil)
        for snapshot in [new, new.forWidgets, HeraSnapshot(day: new.day, updatedAt: Self.now)] {
            let message = try #require(snapshot.message["snapshot"] as? Data), old = try JSONDecoder().decode(Before.self, from: message)
            #expect(old.day == snapshot.day && old.scores.map(\.result) == snapshot.scores.map(\.result) && old.energy.count == snapshot.energy.count && old.headline == snapshot.headline)
            #expect(old.version == 1, "Older versions never looked at it, so it can't be raised without a plan")
            #expect(try Self.file.decoder.decode(Before.self, from: Self.file.encoder.encode(snapshot)).scores.count == snapshot.scores.count)
        }
    }
}
