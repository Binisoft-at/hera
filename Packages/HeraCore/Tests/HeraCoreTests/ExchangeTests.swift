import Foundation
import Testing
@testable import HeraCore

@Suite("Facts from the other apps")
struct ExchangeTests {
    private let day = DayKey(year: 2026, month: 3, day: 10)
    private let vienna = TimeZone(identifier: "Europe/Vienna")!

    private func file(_ source: String, _ facts: String, day: String = "2026-03-10") -> Data {
        Data(#"{"v":1,"source":"\#(source)","day":"\#(day)","generatedAt":"2026-03-10T22:00:00+01:00","facts":[\#(facts)]}"#.utf8)
    }

    private func folder(_ files: [String: Data]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for (path, data) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        return root
    }

    @Test("Reads all apps, skips Hera's own folder and unchanged files, and reports broken ones")
    func scan() throws {
        let root = try folder([
            "Nina/exchange/days/2026-03-10.json": file("nina", #"{"id":"kcal-2026-03-10","kind":"value","metric":"kcal","value":2100,"origin":"app"}"#),
            "Hera/exchange/days/2026-03-10.json": file("hera", ""),
            "Theo/exchange/days/2026-03-10.json": Data("{".utf8),
            "Theo/exchange/days/notes.txt": Data("x".utf8),
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let first = ExchangeFolders.scan(root: root)
        #expect(first.files.map(\.source) == ["nina"])
        #expect(first.problems.map(\.app) == ["Theo"])
        let second = ExchangeFolders.scan(root: root, known: first.seen)
        #expect(second.files.isEmpty)
        #expect(second.problems.count == 1)
    }

    @Test("Sorts facts into the day and never uses numbers another app got from Apple Health")
    func combine() throws {
        let nina = file("nina", """
        {"id":"kcal-1","kind":"value","metric":"kcal","value":2100,"origin":"app"},
        {"id":"w-1","kind":"value","metric":"body_weight_kg","value":99,"origin":"health"},
        {"id":"h-1","kind":"habit.done","ref":"logged","origin":"app"}
        """)
        let id = "6F1A2C00-0000-4000-8000-000000000001"
        let george = file("george", """
        {"id":"wo-\(id)","kind":"workout.done","ref":"x","refTitle":"Upper","at":"2026-03-10T18:00:00+01:00","origin":"app"},
        {"id":"cardio-\(id.lowercased())","kind":"cardio.done","ref":"x","refTitle":"Upper","origin":"app"}
        """)
        let theo = file("theo", """
        {"id":"task-1","kind":"task.done","title":"A","at":"2026-03-10T15:00:00+01:00","origin":"app"},
        {"id":"task-2","kind":"task.done","title":"B","at":"2026-03-10T22:30:00+01:00","origin":"app"},
        {"id":"ph-1","kind":"ph","value":1.5,"origin":"app"},{"id":"ph-2","kind":"ph","value":0.5,"origin":"app"}
        """)
        let finn = file("finn", """
        {"id":"nw","kind":"value","metric":"net_worth","value":5000,"origin":"app"},
        {"id":"sp-1","kind":"spending","ref":"grp-1","refTitle":"Eating out","value":31.5,"currency":"EUR","origin":"app"}
        """)
        let files = try [nina, george, theo, finn].map { try ExchangeReader.dayFile($0).get().file }
        let facts = AppFacts.combine(day: day, files: files, timeZone: vienna)
        #expect(facts.kcal == 2100)
        #expect(facts.weight == nil)
        #expect(facts.foodHabits == ["logged"])
        #expect(facts.workouts.first?.id == UUID(uuidString: id))
        #expect(facts.workouts.first?.hasCardio == true)
        #expect(facts.tasksDone == 2)
        #expect(facts.lateTasks == 1)
        #expect(facts.focusedMinutes == 100)
        #expect(facts.spending.map(\.amount) == [31.5])
        #expect(facts.extra.isEmpty)
    }

    @Test("A missing fact is only zero when the app was in use before and opened since")
    func zeroOrUnknown() {
        let seen = Date(timeIntervalSince1970: 1_773_169_200)   // 10 March 2026, 20:00 in Vienna
        let coverage = AppCoverage(files: [("finn", "2026-03-05")], sources: [("finn", seen)], timeZone: vienna)
        #expect(coverage.isZeroKnown(.finn, on: DayKey(year: 2026, month: 3, day: 7)))
        #expect(!coverage.isZeroKnown(.finn, on: DayKey(year: 2026, month: 3, day: 1)))
        #expect(!coverage.isZeroKnown(.finn, on: DayKey(year: 2026, month: 3, day: 12)))
        #expect(!coverage.isZeroKnown(.maria, on: DayKey(year: 2026, month: 3, day: 7)))
    }
}
