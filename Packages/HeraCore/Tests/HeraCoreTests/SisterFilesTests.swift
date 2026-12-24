import Foundation
import HeraBase
import Testing
@testable import HeraCore

/// The way of a score file from the shared folder into the Health Score, when something about the file is wrong.
@Suite("Unusual files of the sister apps")
struct SisterFilesTests {
    typealias Files = SisterScoreTests
    static let now = Files.now, zone = Files.zone
    static var today: DayKey { Files.today }

    /// Sixty days of Alex, calculated, and an empty shared folder.
    private struct Place {
        let folder: SisterScoreTests.Folder, store: MemoryDayStore, calculator: DayCalculator, inputs: CalculationInputs

        init() async throws {
            let world = DemoWorld(now: SisterFilesTests.now, timeZone: SisterFilesTests.zone, count: 60)
            folder = try SisterScoreTests.Folder()
            store = MemoryDayStore(days: world.health.days, files: world.files)
            calculator = DayCalculator(store: store)
            inputs = DemoPersonTests.inputs(world, now: SisterFilesTests.now)
            _ = try await calculator.run(from: nil, inputs: inputs)
        }

        func look(_ app: SiblingApp) async throws -> SisterLook { try await calculator.readSister(app, in: folder.url) }
        func standing() async throws -> HealthStanding { try #require(try await calculator.refreshStanding(inputs: inputs).today) }
    }

    @Test("A file of a newer version, or a broken one, takes nothing away and is told once it is seen", arguments: ["newer", "broken", "cut", "empty", "foreign"])
    func damaged(_ kind: String) async throws {
        let place = try await Place(), own = try await place.standing()
        #expect(own[.wellbeing]?.source == .hera && own[.wellbeing]?.value != nil)
        let good = [Files.entry("mind", Self.today - 1, 63), Files.entry("soul", Self.today - 1, 58)]
        try place.folder.write(.maria, good)
        let first = try await place.look(.maria), with = try await place.standing()
        #expect(first.isNewSource && first.problem == nil && with[.wellbeing]?.value == 63 && with[.calm]?.value == 58)

        switch kind {
        case "newer": try place.folder.write(.maria, [Files.entry("mind", Self.today - 1, 20)], version: 2)
        case "broken": try place.folder.write(Data("not json at all".utf8), for: .maria)
        case "cut": try place.folder.write(Data(#"{"v":1,"source":"maria","scores":[{"kind":"mind","day":"2026-"#.utf8), for: .maria)
        case "empty": try place.folder.write(Data(), for: .maria)
        default: try place.folder.write(.maria, good, source: "somebody")
        }
        let second = try await place.look(.maria)
        #expect(second.problem?.app == "maria" && second.problem?.reason.isEmpty == false && second.changedKinds.isEmpty && second.firstChanged == nil)
        // What was known still counts, and the page can still say since when.
        #expect(second.newest.map(\.value).sorted() == [58, 63] && second.writtenAt == first.writtenAt)
        #expect(try await place.standing() == with)
        // It says so with every look until the file is good again.
        #expect(try await place.look(.maria).problem != nil)
        try place.folder.write(.maria, [Files.entry("mind", Self.today - 1, 65)])
        let third = try await place.look(.maria), after = try await place.standing()
        #expect(third.problem == nil && third.changedKinds.contains(.mind) && after[.wellbeing]?.value == 65)
    }

    @Test("Nothing but unusable files: the score is Hera's own to the last bit")
    func onlyDamaged() async throws {
        let place = try await Place(), own = try await place.standing()
        try place.folder.write(.maria, [Files.entry("mind", Self.today - 1, 20)], version: 9)
        try place.folder.write(Data(#"{"v":9,"source":"george"}"#.utf8), for: .george)
        try place.folder.write(Data("{".utf8), for: .nina)
        for app in SisterScoreFile.supportedApps {
            let look = try await place.look(app)
            #expect(look.problem != nil && look.newest.isEmpty && look.fitness == nil && !look.isNewSource)
        }
        #expect(try await place.standing() == own)
        #expect(await place.calculator.openWork() == nil, "nothing to calculate again")
    }

    @Test("Older than six weeks counts no more, one day younger still does a little")
    func old() async throws {
        let place = try await Place(), own = try await place.standing()
        for (back, isGone) in [(44, true), (43, true), (42, false)] {
            try place.folder.write(.maria, [Files.entry("mind", Self.today - back, 5), Files.entry("soul", Self.today - back, 5)])
            _ = try await place.look(.maria)
            let standing = try await place.standing()
            #expect((standing[.wellbeing] == own[.wellbeing]) == isGone && (standing[.calm] == own[.calm]) == isGone, "\(back) days")
            if !isGone, let mixed = standing[.wellbeing]?.value, let alone = own[.wellbeing]?.value { #expect(mixed < alone && alone - mixed < 5, "\(alone) → \(mixed)") }
        }
    }

    @Test("George's own number goes after six weeks too")
    func oldFitness() async throws {
        let place = try await Place()
        func write(_ day: DayKey) throws {
            let entry: [String: Any] = ["day": day.text, "score": 71, "coverage": 90, "parts": ["cardio": 70, "strength": 80, "consistency": 75]]
            let file: [String: Any] = ["v": 1, "source": "george", "appVersion": "1.0", "generatedAt": ISO8601DateFormatter().string(from: Self.now), "timeZone": Self.zone.identifier,
                                       "scoreVersion": "fitness.v1", "goal": "fitness", "current": ["day": day.text, "score": 71, "coverage": 90, "parts": [:] as [String: Any]], "days": [entry]]
            try place.folder.write(JSONSerialization.data(withJSONObject: file), for: .george)
        }
        try write(Self.today - 41)
        #expect(try await place.look(.george).problem == nil)
        #expect(try await place.calculator.refreshStanding(inputs: place.inputs).fitness?.score == 71)
        try write(Self.today - 43)
        #expect(try await place.look(.george).problem == nil)
        let history = try await place.calculator.refreshStanding(inputs: place.inputs)
        #expect(history.fitness == nil && history.today?[.fitness]?.source == .hera)
    }

    @Test("A score from the future never counts before its day")
    func future() async throws {
        let place = try await Place(), own = try await place.standing()
        // Tomorrow is possible: the two apps can have counted the day in different time zones.
        try place.folder.write(.maria, [Files.entry("mind", Self.today + 1, 5)])
        // The day after tomorrow, and a file that says it was written in a year.
        let read = SisterScoreFile.read(.maria, in: place.folder.url, now: Self.now)
        guard case .delivery(let delivery, _) = read else { Issue.record("\(read)"); return }
        #expect(delivery.scores.map(\.day) == [Self.today + 1])
        try place.folder.write(.maria, [Files.entry("mind", Self.today + 2, 5), Files.entry("mind", Self.today + 400, 5)], at: Self.now + 365 * 86_400)
        guard case .delivery(let far, _) = SisterScoreFile.read(.maria, in: place.folder.url, now: Self.now) else { Issue.record("not read"); return }
        #expect(far.scores.isEmpty && far.skipped == 2)
        // Whatever got into the store: the standing of today only looks back.
        var book = SisterScoreBook()
        book.scores = [SisterScore(kind: .mind, day: Self.today, value: 5, confidence: .high), SisterScore(kind: .mind, day: Self.today + 1, value: 5, confidence: .high)]
        await place.store.cache(try JSONEncoder().encode(book), for: SisterScoreBook.key(.maria))
        #expect(try await place.standing() == own)
    }

    @Test("A file dated far ahead doesn't take away what is known")
    func futureFile() async throws {
        let place = try await Place()
        try place.folder.write(.maria, [Files.entry("mind", Self.today - 3, 60), Files.entry("mind", Self.today - 1, 63)])
        _ = try await place.look(.maria)
        try place.folder.write(.maria, [Files.entry("mind", Self.today - 1, 64)], at: Self.now + 365 * 86_400)
        _ = try await place.look(.maria)
        #expect(await place.calculator.sisterBook(.maria).scores.map(\.value) == [60, 64])
        #expect(try await place.standing()[.wellbeing]?.value == 64)
    }
}
