import Foundation
import Testing
@testable import HeraCore

/// The score files of Maria, George and Nina, from the shared folder to the Health Score. All numbers are made up.
@Suite("Scores of the sister apps")
struct SisterScoreTests {
    static let now = DayCalculatorTests.now, zone = DayCalculatorTests.zone
    static var today: DayKey { DayCalculatorTests.today }
    static let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures/hera")

    /// A shared folder with files of the three apps in it.
    final class Folder {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        private var writes = 0.0

        init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: url) }

        func write(_ data: Data, for app: SiblingApp) throws {
            let file = SisterScoreFile.url(for: app, in: url)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
            // Two files of one test are written within the same moment.
            writes += 1
            try FileManager.default.setAttributes([.modificationDate: SisterScoreTests.now.addingTimeInterval(writes)], ofItemAtPath: file.path)
        }

        func write(_ app: SiblingApp, _ scores: [[String: Any]], at date: Date = SisterScoreTests.now, version: Int = 1, source: String? = nil) throws {
            let stamp = ISO8601DateFormatter()
            try write(JSONSerialization.data(withJSONObject: ["v": version, "source": source ?? app.rawValue, "appVersion": "1.0", "writtenAt": stamp.string(from: date), "scoreVersion": 2,
                                                              "scores": scores, "later": ["something": "new"]] as [String: Any]), for: app)
        }

        func remove(_ app: SiblingApp) throws { try FileManager.default.removeItem(at: SisterScoreFile.url(for: app, in: url)) }
    }

    static func entry(_ kind: String, _ day: DayKey, _ value: Any = 63, more: [String: Any] = [:]) -> [String: Any] {
        ["kind": kind, "day": day.text, "value": value, "confidence": "high", "isRunning": false].merging(more) { $1 }
    }

    private func delivery(_ app: SiblingApp, _ folder: Folder, known: Date? = nil) throws -> SisterDelivery {
        guard case .delivery(let delivery, _) = SisterScoreFile.read(app, in: folder.url, known: known, now: Self.now) else { throw CocoaError(.fileReadUnknown) }
        return delivery
    }

    private func problem(_ app: SiblingApp, _ folder: Folder) -> String? {
        HeraLanguage.$forced.withValue(true) {
            if case .unreadable(let reason) = SisterScoreFile.read(app, in: folder.url, now: Self.now) { reason } else { nil }
        }
    }

    // MARK: The files

    @Test("A file of Maria, with everything that can be in it")
    func maria() throws {
        let folder = try Folder(), long = String(repeating: "ruhig atmen ", count: 20)
        try folder.write(.maria, [
            Self.entry("mind", Self.today, 63.4, more: ["parts": [["id": "mood", "value": 70, "weight": 60, "en": "Mood", "de": "Stimmung"], ["id": "calm", "value": 130, "weight": 40]],
                                                        "tip": ["en": "Two  minutes\nof breathing.", "de": long, "url": "maria://breathe"]]),
            Self.entry("soul", Self.today - 3, 58, more: ["confidence": "sure", "tip": ["en": "Look here.", "url": "https://example.com"], "isRunning": true]),
            Self.entry("dreams", Self.today), Self.entry("fitness", Self.today),
        ])
        let scores = try delivery(.maria, folder).scores
        #expect(scores.map(\.kind) == [.soul, .mind])
        let mind = try #require(scores.last), soul = try #require(scores.first)
        #expect(mind.value == 63.4 && mind.confidence == .high && !mind.isRunning && mind.scoreVersion == 2)
        // A broken part goes, the day stays.
        #expect(mind.parts == [SisterScorePart(id: "mood", value: 70, weight: 60, title: LocalText("Mood", "Stimmung"))])
        #expect(mind.tip?.text.en == "Two minutes of breathing." && mind.tip?.url?.absoluteString == "maria://breathe")
        let short = try #require(mind.tip?.text.de)
        #expect(short.count <= 140 && short.hasSuffix("ruhig…") || short.hasSuffix("atmen…"))
        #expect(soul.confidence == .low && soul.isRunning && soul.tip?.url == nil && soul.tip?.text.de == "Look here.")
    }

    @Test("What can't be true is left out and counted")
    func broken() throws {
        let folder = try Folder()
        try folder.write(.nina, [
            Self.entry("nutrition", Self.today, 71), ["kind": "nutrition", "day": "2026-13-40", "value": 50], Self.entry("nutrition", Self.today - 1, 101), Self.entry("nutrition", Self.today - 2, -1),
            Self.entry("nutrition", Self.today - 3, "good"), Self.entry("nutrition", Self.today + 2), ["day": Self.today.text], Self.entry("nutrition", Self.today, 72),
        ])
        let read = try delivery(.nina, folder)
        // Twice the same day: the last one counts.
        #expect(read.scores.map(\.value) == [72] && read.skipped == 6)
    }

    @Test("Files Hera can't use say why")
    func unreadable() throws {
        let folder = try Folder()
        #expect(SisterScoreFile.read(.maria, in: folder.url) == .gone)
        #expect(SisterScoreFile.read(.maria, in: folder.url.appending(path: "nowhere")) == .unchanged)
        try folder.write(.maria, [], version: 2)
        #expect(problem(.maria, folder) == "Maria ist neuer, bitte aktualisiere Hera")
        try folder.write(.maria, [], source: "nina")
        #expect(problem(.maria, folder) == "Die Datei ist nicht von Maria")
        for (text, reason) in [("", "Die Datei ist leer"), ("[]", "Die Datei ist nicht lesbar"), ("{", "Die Datei ist nicht lesbar"), (#"{"v":1,"source":"maria"}"#, "„scores“ fehlt"),
                               (#"{"v":1,"source":"maria","scores":5}"#, "„scores“ hat den falschen Typ")] {
            try folder.write(Data(text.utf8), for: .maria)
            #expect(problem(.maria, folder) == reason, "\(text)")
        }
        try folder.write(Data(repeating: 32, count: 256 * 1024 + 1), for: .maria)
        #expect(problem(.maria, folder) == "Die Datei ist zu groß")
        try folder.write(Data(#"{"v":7,"source":"george","days":[]}"#.utf8), for: .george)
        #expect(problem(.george, folder) == "George ist neuer, bitte aktualisiere Hera")
    }

    @Test("Maria's own sample file")
    func mariasSample() throws {
        let folder = try Folder(), last = DayKey("2026-12-24")!
        try folder.write(Data(contentsOf: Self.fixtures.appending(path: "maria-score.json")), for: .maria)
        guard case .delivery(let read, _) = SisterScoreFile.read(.maria, in: folder.url, now: last.start(in: Self.zone).addingTimeInterval(9 * 3_600)) else {
            Issue.record("not read")
            return
        }
        #expect(read.skipped == 0 && read.scores.map(\.day) == [last - 2, last - 2, last - 1, last - 1, last, last])
        #expect(read.scores.filter { $0.kind == .mind }.map(\.value) == [76, 73, 76] && read.scores.filter { $0.kind == .soul }.map(\.value) == [75, 75, 80])
        // Nothing of hers is lost: every part has a name in both languages, and the shares add up.
        #expect(read.scores.allSatisfy { $0.parts.map(\.weight).reduce(0, +) == 100 && $0.parts.allSatisfy { $0.title.en != $0.id && $0.title.de != $0.id } })
        let tips = read.scores.compactMap(\.tip)
        #expect(tips.compactMap(\.url?.absoluteString) == ["maria://breathe", "maria://write"] && tips.last?.text.de == "Melde dich bei jemandem, der dir wichtig ist.")
        #expect(read.scores[1].confidence == .low && read.scores[1].kind == .soul)
    }

    @Test("Nina's own sample file")
    func ninasSample() throws {
        let folder = try Folder(), today = DayKey("2030-03-14")!
        try folder.write(Data(contentsOf: Self.fixtures.appending(path: "nina-score.json")), for: .nina)
        guard case .delivery(let read, _) = SisterScoreFile.read(.nina, in: folder.url, now: today.start(in: Self.zone).addingTimeInterval(9 * 3_600)) else {
            Issue.record("not read")
            return
        }
        #expect(read.skipped == 0 && read.scores.map(\.day) == [today - 1, today] && read.scores.map(\.value) == [80, 71] && read.scores.map(\.isRunning) == [false, true])
        #expect(read.scores.allSatisfy { $0.kind == .nutrition && $0.parts.map(\.weight).reduce(0, +) == 100 })
        #expect(read.scores.last?.tip?.url?.absoluteString == "nina://score?day=2030-03-14")

        // Every part of hers stands on the page, also the ones Hera doesn't know herself, and together they are her number.
        HeraLanguage.$forced.withValue(true) {
            var day = NutritionEngine.day(NutritionInput(day: today - 1, totals: [.calories: 2_300, .fiber: 27], log: .over, profile: DemoHealth.profile))
            #expect(day.ninasParts == nil && !day.isFromNina)
            day.take(read.scores[0])
            let rows = day.score.drivers.compactMap { driver in day.text(for: driver).map { (id: driver.id, text: $0, quality: day.quality(driver) ?? -1) } }
            #expect(rows.count == read.scores[0].parts.count && zip(rows, read.scores[0].parts).allSatisfy { abs($0.quality - $1.value) < 1e-9 })
            #expect(rows.first { $0.id == "proteinMeals" }?.text == ScoreRowText(title: "Eiweiß je Mahlzeit", value: "75\u{00A0}/\u{00A0}100", explanation: "Das beurteilt Nina nach deinen Mahlzeiten."))
            #expect(rows.first { $0.id == "vegetables" }?.text.explanation.hasPrefix("Das beurteilt Nina nach deinen Mahlzeiten. ") == true)
            #expect(rows.first { $0.id == "fibre" }?.text.value == "27\u{00A0}g")
            #expect(!rows.contains { $0.text.value == "–" || $0.text.explanation.contains("zählt es nicht mit") })
            // Her sample has 10 g of alcohol: 3 points, which stand in no part of the file. Without any drink nothing is said about it.
            #expect(abs(100 + day.score.drivers.reduce(0) { $0 + $1.effect } - 83) < 0.5 && day.alcoholText == nil)
            day.intake[.alcohol] = 10
            day.take(read.scores[0])
            #expect(day.alcoholPoints == 3 && day.alcoholText == "Alkohol hat 3 Punkte gekostet.")
        }
    }

    @Test("George's own sample file")
    func george() throws {
        let folder = try Folder()
        try folder.write(Data(contentsOf: Self.fixtures.appending(path: "fitness.json")), for: .george)
        guard case .delivery(let read, _) = SisterScoreFile.read(.george, in: folder.url, now: DayKey("2026-12-22")!.start(in: Self.zone).addingTimeInterval(20 * 3_600)) else {
            Issue.record("not read")
            return
        }
        #expect(read.fitness == FitnessState(day: DayKey("2026-12-22")!, score: 72, change: 4) && read.skipped == 0)
        #expect(read.scores.map(\.value) == [71, 71, 72] && read.scores.allSatisfy { $0.confidence == .high && $0.kind == .fitness })
        // His recovery and body values never get in: they are made of Hera's own numbers.
        #expect(read.scores.allSatisfy { $0.parts.map(\.id) == ["cardio", "strength", "consistency"] && $0.parts.map(\.weight) == [30, 20, 20] })
        HeraLanguage.$forced.withValue(false) {
            #expect(read.fitness?.band == "Strong" && read.fitness?.changeText == "+4 since you started")
        }
        #expect(SisterScoreFile.changedNotification(.george) == HeraFitness.changedNotification)
        #expect(HeraFitnessParts.trained(.init(cardio: 50), goal: "something new").map(\.weight) == [30])
    }

    // MARK: The book

    private func calculator() -> DayCalculator { DayCalculator(store: MemoryDayStore()) }

    @Test("Read, unchanged, changed, gone")
    func book() async throws {
        let folder = try Folder(), calculator = calculator()
        var look = try await calculator.readSister(.maria, in: folder.url)
        #expect(look == SisterLook())
        try folder.write(.maria, [Self.entry("mind", Self.today - 1), Self.entry("mind", Self.today - 90), Self.entry("soul", Self.today - 1, 58)])
        look = try await calculator.readSister(.maria, in: folder.url)
        #expect(look.changedKinds == [.mind, .soul] && look.firstChanged == Self.today - 90 && look.isNewSource && look.problem == nil)
        #expect(look.newest.map(\.value) == [63, 58] && look.writtenAt == Self.now)
        // Mind and Soul are no part of the daily scores.
        #expect(await calculator.openWork() == nil)

        look = try await calculator.readSister(.maria, in: folder.url)
        #expect(look.changedKinds.isEmpty && look.firstChanged == nil && look.newest.map(\.value) == [63, 58])

        // Yesterday is gone from a complete file. The day that was already too old for it stays.
        try folder.write(.maria, [Self.entry("mind", Self.today, 65)])
        look = try await calculator.readSister(.maria, in: folder.url)
        #expect(look.changedKinds == [.mind, .soul] && look.firstChanged == Self.today - 1)
        var book = await calculator.sisterBook(.maria)
        #expect(book.scores.map(\.day) == [Self.today - 90, Self.today])

        // A broken entry isn't a day that is gone.
        try folder.write(.maria, [["kind": "mind", "day": Self.today.text, "value": 400]])
        look = try await calculator.readSister(.maria, in: folder.url)
        #expect(look.problem?.app == "maria" && look.changedKinds.isEmpty)
        #expect(await calculator.sisterBook(.maria).scores.count == 2)

        try folder.remove(.maria)
        look = try await calculator.readSister(.maria, in: folder.url)
        // Taken back is what the file held. The day it was already too old for stays, as with a newer file.
        #expect(look.changedKinds == [.mind] && look.firstChanged == Self.today && look.hasStopped && look.writtenAt == nil && look.newest.isEmpty)
        book = await calculator.sisterBook(.maria)
        #expect(book.scores.map(\.day) == [Self.today - 90] && book.writtenAt == nil)
        #expect(try await calculator.readSister(.maria, in: folder.url) == SisterLook())
        #expect(await calculator.sisterBook(.maria) == book)
        try folder.write(.maria, [Self.entry("mind", Self.today, 65)])
        look = try await calculator.readSister(.maria, in: folder.url)
        #expect(look.isNewSource && !look.hasStopped && look.newest.map(\.value) == [65])
        #expect(SisterScoreBook.key(.maria).hasPrefix("local."))
    }

    @Test("Nina's number is the one of the day, from the first day that changed")
    func nina() async throws {
        let demo = DemoHealth(count: 40, now: Self.now, timeZone: Self.zone), store = MemoryDayStore(days: demo.days), calculator = DayCalculator(store: store), folder = try Folder()
        let inputs = DayCalculatorTests.inputs(demo), own = try await calculator.run(from: nil, inputs: inputs)
        try folder.write(.nina, [
            Self.entry("nutrition", Self.today - 2, 71, more: ["parts": [["id": "fibre", "value": 40, "weight": 60, "en": "Fibre", "de": "Ballaststoffe"],
                                                                         ["id": "meals", "value": 90, "weight": 40, "en": "Meals", "de": "Mahlzeiten"]]]),
            Self.entry("nutrition", Self.today, 44, more: ["isRunning": true]),
        ])
        let look = try await calculator.readSister(.nina, in: folder.url)
        #expect(look.isNewSource && look.firstChanged == Self.today - 2)
        #expect(await calculator.openWork()?.from == Self.today - 2)
        #expect(try await calculator.fullRunReason(inputs) == nil)
        let result = try await calculator.run(from: look.firstChanged, inputs: inputs)
        #expect(await calculator.openWork() == nil)

        let day = try #require(result.records.first { $0.day == Self.today - 2 }), before = try #require(own.records.first { $0.day == Self.today - 2 })
        #expect(day.nutrition.score.value == 71 && day.nutrition.score.engine == "nina.2" && day.nutrition.score.state == .ready)
        #expect(day.nutrition.isFromNina && !before.nutrition.isFromNina, "the page says whose number it is")
        #expect(day[.nutrition] == 71 && result.series[.nutrition]?[Self.today - 2] == 71)
        #expect(abs((day.nutrition.quality(.fibre) ?? 0) - 40) < 1e-9 && day.nutrition.weakest == .fibre)
        let drivers = day.nutrition.score.drivers.reduce(0) { $0 + $1.effect }
        // 0.6 · 40 + 0.4 · 90
        #expect(abs(100 + drivers - 60) < 1e-9)
        // The nutrients and targets stay Hera's.
        #expect(day.nutrition.intake == before.nutrition.intake && day.nutrition.macros == before.nutrition.macros)
        #expect(result.records.first { $0.day == Self.today - 1 }?.nutrition.score == own.records.first { $0.day == Self.today - 1 }?.nutrition.score)
        // A running day is shown, but it isn't in the mean of the six weeks.
        #expect(result.records.last?.nutrition.score.value == 44 && result.records.last?.nutrition.score.state == .provisional)
        let six = try await calculator.standing(inputs, series: result.series, today: nil)
        #expect(six.today?[.nutrition]?.source == .hera)

        try folder.remove(.nina)
        let gone = try await calculator.readSister(.nina, in: folder.url)
        #expect(gone.firstChanged == Self.today - 2 && gone.hasStopped && !gone.isNewSource)
        #expect(try await calculator.run(from: gone.firstChanged, inputs: inputs).records.suffix(3) == own.records.suffix(3))
    }

    @Test("The Health Score is stored with every run, and can be refreshed alone")
    func stored() async throws {
        let demo = DemoHealth(count: 70, now: Self.now, timeZone: Self.zone), store = MemoryDayStore(days: demo.days), calculator = DayCalculator(store: store), folder = try Folder()
        var inputs = DayCalculatorTests.inputs(demo)
        inputs.person.profile.birthDay = DayKey("1990-05-04")
        let run = try await calculator.run(from: nil, inputs: inputs)
        #expect(run.health.today?.day == Self.today && run.health.today?.value != nil)
        #expect(run.series[.healthScore] == run.health.series[.healthScore] && run.series[.bodyScore]?.isEmpty == false)
        let cached = try #require(try await store.cached(HealthHistory.key))
        #expect(try JSONDecoder().decode(HealthHistory.self, from: cached).standings == run.health.standings)

        try folder.write(.maria, [Self.entry("mind", Self.today - 1, 40)])
        try folder.write(Data(contentsOf: Self.fixtures.appending(path: "fitness.json")), for: .george)
        _ = try await calculator.readSister(.maria, in: folder.url)
        _ = try await calculator.readSister(.george, in: folder.url)
        let fresh = try await calculator.refreshStanding(inputs: inputs)
        #expect(fresh.today?[.wellbeing]?.value == 40 && fresh.today?[.wellbeing]?.source == .app(.maria, day: Self.today - 1))
        #expect(fresh.fitness?.score == 72)
        let series = try await store.allSeries()
        #expect(series[.healthScore] == fresh.series[.healthScore] && series[.steps] == run.series[.steps])
        // Somebody under 18 has none, and no old line stays.
        inputs.person.profile.birthDay = Self.today - 17 * 365
        let young = try await calculator.refreshStanding(inputs: inputs)
        #expect(young.today == nil)
        #expect(try await store.allSeries()[.healthScore] == nil)
    }

    // MARK: In the Health Score

    private func standing(_ states: [SisterScoreKind: [DayKey: SisterScore]], own: HealthWindow = HealthEngineTests.everything) throws -> HealthStanding {
        try HealthEngineTests.standing(own, Sisters(HealthInputs(today: HealthEngineTests.today, states: states)))
    }

    private func mind(_ back: Int, _ value: Double = 63, _ confidence: Confidence = .high, running: Bool = false) -> [DayKey: SisterScore] {
        let day = HealthEngineTests.today - 1 - back
        return [day: SisterScore(kind: .mind, day: day, value: value, confidence: confidence, isRunning: running)]
    }

    @Test("Maria's number is shown as it is, and fades between two and six weeks")
    func fading() throws {
        let own = try #require(HealthEngineTests.standing(HealthEngineTests.everything)[.wellbeing]?.value)
        for back in 0...14 { #expect(try standing([.mind: mind(back)])[.wellbeing]?.value == 63) }
        let values = try (14...42).map { try standing([.mind: mind($0)])[.wellbeing]?.value ?? 0 }
        #expect(values.first == 63 && abs((values.last ?? 0) - own) < 1e-9)
        #expect(zip(values, values.dropFirst()).allSatisfy { $1 >= $0 && $1 - $0 < 0.5 })
        #expect(try standing([.mind: mind(42)])[.wellbeing]?.source == .hera && standing([.mind: mind(41)])[.wellbeing]?.source != .hera)
        // Older scores don't pull at the newest one.
        #expect(try standing([.mind: mind(0).merging(mind(1, 10)) { a, _ in a }])[.wellbeing]?.value == 63)
        // A score for today would change during the day, and a running one isn't finished.
        #expect(try standing([.mind: mind(-1)])[.wellbeing]?.source == .hera && standing([.mind: mind(0, running: true)])[.wellbeing]?.source == .hera)
    }

    @Test("Everything but Maria's newest number is an average, and is marked as one")
    func averages() {
        let day = HealthEngineTests.today - 1
        #expect(HealthSource.hera.isAverage && HealthSource.app(.george, day: day).isAverage && HealthSource.app(.nina, day: day).isAverage)
        #expect(!HealthSource.app(.maria, day: day).isAverage)
    }

    @Test("How sure the app is decides the weight")
    func confidence() throws {
        for (confidence, coverage) in [(Confidence.high, 1.0), (.medium, 0.8), (.low, 0.5)] { #expect(try standing([.mind: mind(0, 63, confidence)])[.wellbeing]?.coverage == coverage) }
    }

    @Test("People count once, with and without them in Maria's score")
    func people() throws {
        let day = HealthEngineTests.today - 1
        func soul(_ parts: [String], back: Int = 0) -> [SisterScoreKind: [DayKey: SisterScore]] {
            [.soul: [day - back: SisterScore(kind: .soul, day: day - back, value: 58, confidence: .high,
                                             parts: parts.map { SisterScorePart(id: $0, value: 50, weight: 10, title: LocalText($0, $0)) })]]
        }
        let own = try HealthEngineTests.standing(HealthEngineTests.everything)
        let with = try standing(soul(["meaning", "connection"])), without = try standing(soul(["meaning"]))
        #expect(abs((with[.calm]?.share ?? 0) - 0.3 * 0.85) < 1e-9 && with[.connection]?.share == 0)
        #expect(abs((without[.calm]?.share ?? 0) - 0.3 * 0.45) < 1e-9 && without[.connection] == own[.connection])
        // Halfway back both count a part, together never more than usual.
        let half = try standing(soul(["connection"], back: 28))
        #expect(abs((half[.calm]?.share ?? 0) + (half[.connection]?.share ?? 0) - 0.3 * 0.85) < 1e-6 && (half[.connection]?.share ?? 0) > 0)
        // Who leaves out calm still has the people.
        let left = try #require(HealthEngine.standing(on: HealthEngineTests.today, HealthEngineTests.everything,
                                                      Sisters(HealthInputs(today: HealthEngineTests.today, states: soul(["connection"]))), leftOut: ["calm"]))
        #expect((left[.connection]?.share ?? 0) > 0.2)
    }

    @Test("From George only what somebody does and can do, over two weeks")
    func fitness() throws {
        let today = HealthEngineTests.today
        func entries(_ parts: (Int) -> HeraFitnessFile.Parts, goal: String = "fitness") -> [SisterScoreKind: [DayKey: SisterScore]] {
            [.fitness: Dictionary(uniqueKeysWithValues: (1...20).map { back in
                (today - back, SisterScore(kind: .fitness, day: today - back, value: 99, confidence: .high, parts: HeraFitnessParts.trained(parts(back), goal: goal)))
            })]
        }
        let even = try standing(entries { _ in .init(cardio: 60, strength: 80, consistency: 90, body: 0, recovery: 0) })
        // (60 · 30 + 80 · 20 + 90 · 20) / 70
        #expect(abs((even[.fitness]?.value ?? 0) - 74.2857) < 1e-3)
        #expect(even[.fitness]?.measures.map(\.id) == ["cardio", "strength", "consistency"])
        let strong = try standing(entries({ _ in .init(cardio: 60, strength: 80, consistency: 90) }, goal: "strength"))
        // (60 · 15 + 80 · 40 + 90 · 20) / 75
        #expect(abs((strong[.fitness]?.value ?? 0) - 78.6667) < 1e-3)
        // Fourteen days, not twenty.
        let recent = try standing(entries { .init(cardio: $0 <= 14 ? 60 : 0, strength: 60) })
        #expect(abs((recent[.fitness]?.value ?? 0) - 60) < 1e-9)
        // One part alone says too little.
        #expect(try standing(entries { _ in .init(cardio: 60) })[.fitness]?.source == .hera)
    }

    @Test("The same numbers in the day files are ignored")
    func dayFiles() throws {
        let day = DayKey("2026-12-22")!
        func file(_ source: String, _ metrics: [String]) throws -> ExchangeDayFile {
            let facts = metrics.map { ["id": "\(source)-\($0)", "kind": "value", "metric": $0, "value": 55, "origin": "app"] as [String: Any] }
            let json: [String: Any] = ["v": 1, "source": source, "day": day.text, "generatedAt": "2026-12-22T20:00:00+01:00", "facts": facts]
            return try JSONDecoder().decode(ExchangeDayFile.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let files = try [file("maria", ["mind_score", "soul_score", "mindful_min"]), file("george", ["fitness_score", "fitness_strength", "fitness_consistency", "energy_before"])]
        let facts = AppFacts.combine(day: day, files: files)
        #expect(facts.mindfulMinutes == 55 && facts.extra == ["george.energy_before": 55])
    }
}
