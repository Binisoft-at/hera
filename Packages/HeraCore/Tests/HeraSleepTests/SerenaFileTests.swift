import Foundation
import HeraBase
import SerenaCore
import Testing
@testable import HeraSleep

/// The file Serena writes for Hera: reading it, and nights whose numbers are hers.
@Suite("Numbers from Serena")
struct SerenaFileTests {
    typealias F = SleepFixture
    static let day = DayKey("2026-12-22")!
    static let written = ISO8601DateFormatter().date(from: "2026-12-22T07:05:00+01:00")!

    /// The test file both apps share.
    static func fixture() throws -> Data {
        var root = URL(filePath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        return try Data(contentsOf: root.appending(path: "SerenaCore/Tests/SerenaCoreTests/Fixtures/hera/sleep.json"))
    }

    static func delivery(_ data: Data) throws -> SerenaDelivery {
        guard case .delivery(let delivery, _) = SerenaFile.read(data, changedAt: written) else { throw CocoaError(.fileReadCorruptFile) }
        return delivery
    }

    /// The fixture with something changed in its second night or at the top.
    static func changed(night: [String: Any?] = [:], top: [String: Any?] = [:]) throws -> Data {
        var file = try #require(try JSONSerialization.jsonObject(with: fixture()) as? [String: Any])
        var nights = try #require(file["nights"] as? [[String: Any]])
        for (key, value) in night { nights[1][key] = value }
        file["nights"] = nights
        for (key, value) in top { file[key] = value }
        return try JSONSerialization.data(withJSONObject: file)
    }

    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    // MARK: Reading

    @Test func theSharedTestFile() throws {
        let delivery = try Self.delivery(Self.fixture())
        #expect(delivery.writtenAt == Self.written && delivery.timeZone == F.vienna && delivery.skipped == 0)
        #expect(delivery.firstDay == Self.day - 62)
        #expect(delivery.nights.map(\.day) == [Self.day - 1, Self.day] && delivery.nights.map(\.isDiary) == [true, false])
        let night = try #require(delivery.nights.last)
        #expect(night.score == 83 && night.parts == ["duration": 77, "continuity": 78, "timing": 74, "depth": 95, "latency": 100])
        #expect(night.asleepMinutes == 437 && night.needMinutes == 495 && night.baseNeedMinutes == 480 && night.debtMinutes == 148 && night.bankMinutes == -148)
        #expect(night.fellAsleep == F.at(Self.day - 1, "23:12") && night.wokeUp == F.at(Self.day, "06:49") && night.takenAt == Self.written)
        // What she couldn't judge is missing and not zero.
        #expect(delivery.nights[0].parts == ["duration": 78, "timing": 86])
        #expect(delivery.tonight == SerenaTonight(day: Self.day + 1, needMinutes: 501, baseNeedMinutes: 480, debtMinutes: 148))
    }

    @Test func onlyAChangedFileIsRead() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(SerenaFile.read(in: root.appendingPathComponent("nowhere")) == .unchanged)
        #expect(SerenaFile.read(in: root) == .gone)
        let serena = root.appendingPathComponent("Serena", isDirectory: true)
        let file = try JSONDecoder().decode(HeraSleepFile.self, from: Self.fixture())
        try HeraWriter.write(file, appFolder: serena)
        guard case .delivery(let delivery, let changedAt) = SerenaFile.read(in: root) else { Issue.record("Not read"); return }
        #expect(delivery.nights.count == 2 && SerenaFile.read(in: root, known: changedAt) == .unchanged)
        #expect(SerenaFile.read(in: root, known: changedAt.addingTimeInterval(-1)) == .delivery(delivery, changedAt: changedAt))
        try HeraWriter.remove(appFolder: serena)
        #expect(SerenaFile.read(in: root, known: changedAt) == .gone)
    }

    @Test func whatCanNotBeReadSaysWhy() throws {
        func reason(_ data: Data) -> String? {
            HeraLanguage.$forced.withValue(true) { if case .unreadable(let reason) = SerenaFile.read(data, changedAt: Self.written) { reason } else { nil } }
        }
        #expect(reason(try Self.changed(top: ["v": 2])) == "Serena ist neuer, bitte aktualisiere Hera")
        #expect(reason(Data()) == "Die Datei ist leer" && reason(Data("{".utf8)) == "Die Datei ist nicht lesbar")
        #expect(reason(try Self.changed(top: ["source": "nina"])) == "Die Datei ist nicht von Serena")
        // Taken for an empty list it would delete every night in Hera.
        #expect(reason(try Self.changed(top: ["nights": nil])) == "„nights“ fehlt")
        #expect(reason(try Self.changed(top: ["nights": "none"])) == "„nights“ hat den falschen Typ")
        #expect(reason(try Self.changed(top: ["timeZone": "Mars"])) == "„timeZone“ fehlt")
        #expect(reason(try Self.changed(top: ["nights": [Any]()])) == nil)
    }

    @Test(arguments: [("day", "2026-13-40"), ("score", 130), ("asleepMin", 0), ("asleepMin", 600), ("needMin", -5), ("sleepStart", ""), ("sleepEnd", "2026-12-21T20:00:00+01:00"),
                      ("sleepEnd", "2026-12-24T06:49:00+01:00"), ("day", "2026-12-24")] as [(String, any Sendable)])
    func aBrokenNightIsSkipped(_ field: String, _ value: any Sendable) throws {
        let delivery = try Self.delivery(Self.changed(night: [field: value]))
        #expect(delivery.nights.map(\.day) == [Self.day - 1] && delivery.skipped == 1, "\(field)")
    }

    // MARK: Taking over

    /// Serena with her diary, another goal and another week; Hera with her standard settings, as she comes out of the box.
    @Test func everyNumberIsHers() throws {
        let demo = F.demo(), logs = DemoSleep.logs(endingOn: F.last.text, clock: F.clock)
        var settings = SerenaSettings()
        settings.sleepGoalMinutes = 450
        settings.schedule[0] = ScheduleDay(weekday: 1, wake: 330, bedtime: 21 * 60 + 15, alarmOn: true)
        let now = F.at(F.last, "20:00")
        let analysis = DayAnalysis.run(HealthDayRecord.input(demo.originals, logs: logs, settings: settings, clock: F.clock, now: now))
        let file = HeraFeed.file(nights: Array(analysis.nights.values), tonight: analysis.tonight, today: F.last.text, now: now, clock: F.clock, appVersion: "1")
        let delivery = try Self.delivery(file.encoded())
        let serena = Dictionary(uniqueKeysWithValues: delivery.nights.map { ($0.day, $0) })
        #expect(serena.count == file.nights.count && serena.count == 45)

        let days = F.days(demo.records, strain: demo.strain)
        let own = SleepEngine.analyse(days: days, profile: Profile(), timeZone: F.vienna)
        let hera = SleepEngine.analyse(days: days, serena: serena, profile: Profile(), timeZone: F.vienna)
        #expect(Set(hera.keys) == Set(own.keys) && hera.contains { $0.value.score.value != own[$0.key]?.score.value })
        for (day, night) in hera {
            let given = try #require(serena[day]), before = try #require(own[day])
            #expect(night.score.value == Double(given.score) && night.asleepMinutes == Double(given.asleepMinutes), "\(day)")
            #expect(night.fellAsleep == given.fellAsleep && night.wokeUp == given.wokeUp && night.need.totalMinutes == given.needMinutes, "\(day)")
            #expect(night.need.baseMinutes == given.baseNeedMinutes && night.need.parts.reduce(0) { $0 + $1.minutes } == given.needMinutes, "\(day)")
            #expect(night.bank.debtMinutes == given.debtMinutes.map(Double.init) && night.bank.balanceMinutes == given.bankMinutes.map(Double.init), "\(day)")
            #expect(night.metrics[.sleepScore] == Double(given.score) && night.metrics[.timeAsleep] == Double(given.asleepMinutes), "\(day)")
            // Parts, weights and score fit together.
            let present = night.score.drivers.filter(\.isAvailable)
            #expect(Dictionary(uniqueKeysWithValues: present.map { ($0.id, Int((night.quality(SleepDriver(rawValue: $0.id)!) ?? -1).rounded())) }) == given.parts, "\(day)")
            #expect(abs(present.reduce(0) { $0 + $1.weight } - 1) < 1e-9 && abs(100 + present.reduce(0) { $0 + $1.effect } - Double(given.score)) <= 1.01, "\(day)")
            // The rest stays what Hera measured.
            #expect(night.stages == before.stages && night.spans == before.spans && night.awakenings == before.awakenings && night.napsBefore == before.napsBefore, "\(day)")
            #expect(night.heartRateDip == before.heartRateDip && night.sourceName == before.sourceName && night.serena?.isAlone == false, "\(day)")
            #expect(night.inBedStart <= night.fellAsleep && night.efficiency <= 100 && night.inBedMinutes >= night.asleepMinutes, "\(day)")
        }
        // A reason that comes to another grade isn't given. The duration follows from her own numbers, so it always fits.
        #expect(hera.values.allSatisfy { $0.serena?.unexplained.contains("duration") == false } && hera.values.contains { $0.serena?.unexplained.isEmpty == true })
        let odd = try #require(hera.values.first { $0.serena?.unexplained.contains("timing") == true })
        HeraLanguage.$forced.withValue(true) { #expect(odd.text(for: .timing).explanation.hasPrefix("Diesen Teil hat Serena bewertet")) }

        let tonight = try #require(delivery.tonight), plan = try #require(SleepEngine.tonight(days: days, serena: serena, outlook: tonight, profile: Profile(), now: now, timeZone: F.vienna))
        #expect(plan.day == tonight.day && plan.need.totalMinutes == tonight.needMinutes && plan.bank?.debtMinutes == tonight.debtMinutes.map(Double.init))
        #expect(abs(plan.wake.timeIntervalSince(plan.lightsOut) / 60 - Double(tonight.needMinutes) - plan.latencyMinutes) <= 5)
        // An old file says nothing about this night.
        let late = SleepEngine.tonight(days: days, outlook: SerenaTonight(day: tonight.day - 1, needMinutes: 700, baseNeedMinutes: 480), profile: Profile(), now: now, timeZone: F.vienna)
        #expect(late == SleepEngine.tonight(days: days, profile: Profile(), now: now, timeZone: F.vienna))
    }

    private func night(_ data: Data, days: [HealthDay] = F.days(F.night(day - 1) + F.night(day)), on day: DayKey = day) throws -> SleepNight {
        let serena = Dictionary(uniqueKeysWithValues: try Self.delivery(data).nights.map { ($0.day, $0) })
        return try #require(SleepEngine.analyse(days: days, serena: serena, profile: Profile(), timeZone: F.vienna)[day])
    }

    @Test func aPartSheLeftOutIsNotAZero() throws {
        let week = F.days((0..<7).flatMap { F.night(Self.day - $0) })
        let night = try night(Self.changed(night: ["components": ["duration": 82, "timing": 74], "score": 80]), days: week)
        #expect(night.score.value == 80 && night.quality(.continuity) == nil && night.quality(.depth) == nil)
        #expect(night.score.drivers.filter(\.isAvailable).map(\.id) == ["duration", "timing"] && night.score.state == .partial(missing: ["continuity", "depth"]))
        #expect(night.driver(.duration)?.weight == 40.0 / 50 && night.driver(.continuity)?.effect == 0)
        HeraLanguage.$forced.withValue(true) {
            #expect(night.text(for: .depth).explanation == "Diesen Teil hat Serena nicht bewertet.")
            // Nobody knows this one, and Hera's own words say why.
            #expect(night.text(for: .latency).explanation.hasPrefix("Deine Uhr merkt sich nicht"))
        }
    }

    @Test func aNightOnlyInHerDiaryBecomesANight() throws {
        let night = try night(Self.fixture(), days: [], on: Self.day - 1)
        #expect(night.score.value == 80 && night.asleepMinutes == 435 && night.bank.debtMinutes == 105 && night.need.totalMinutes == 489)
        #expect(night.serena?.isAlone == true && night.serena?.isDiary == true && !night.usesNote && night.sourceName == nil && !night.chartDiffers)
        // Nobody knows the time in bed, the stages or whether there were breaks.
        #expect(night.metrics[.timeInBed] == nil && night.metrics[.sleepEfficiency] == nil && night.awakeMinutes == nil && night.stages == nil && night.latencyMinutes == nil)
        #expect(!night.knowsTimeInBed && night.quality(.continuity) == nil && night.driver(.continuity)?.value == nil)
        HeraLanguage.$forced.withValue(true) {
            let text = night.text(for: .continuity)
            #expect(text.value == "–" && text.explanation.contains("ist nur dein Schlaf bekannt"))
        }
        // Graded before version 2 of her score, or with a time in bed that only she knows: still no share of the bed.
        let graded = try self.night(Self.changed(night: ["asleepMin": 457, "components": ["duration": 82, "continuity": 100, "timing": 74], "score": 84]), days: [])
        #expect(graded.quality(.continuity) == 100 && graded.driver(.continuity)?.value == nil)
        HeraLanguage.$forced.withValue(true) {
            let text = graded.text(for: .continuity)
            #expect(text.value == "–" && text.explanation.hasPrefix("Diesen Teil hat Serena bewertet"))
        }
        let restless = try self.night(Self.changed(night: ["asleepMin": 400]), days: [])
        #expect(restless.asleepMinutes == 400 && restless.awakeMinutes == 57 && restless.awakenings == nil)
    }

    @Test func anotherFormulaHasNoPoints() throws {
        let known = SerenaFile.knownFormula
        let night = try night(Self.changed(night: ["score": 60], top: ["scoreVersion": known + 1]))
        #expect(night.score.value == 60 && night.quality(.timing) == 74 && night.score.drivers.allSatisfy { $0.effect == 0 && $0.weight == 0 } && night.weakest == nil)
        let earlier = try self.night(Self.fixture()), odd = try self.night(Self.changed(night: ["score": 60]))
        HeraLanguage.$forced.withValue(true) {
            #expect(night.formulaNote(newest: known + 1)?.contains("zählt schon so") == true)
            #expect(earlier.formulaNote(newest: known + 1)?.contains("früheren Rechnung") == true && earlier.formulaNote(newest: known) == nil)
        }
        // A Serena that wasn't updated yet, or a night that is no longer in her file: explained with the weights it was rated with.
        let grades = ["duration": 82, "continuity": 78, "timing": 74, "depth": 95, "latency": 100]
        let before = try self.night(Self.changed(night: ["components": grades, "score": 81], top: ["scoreVersion": 2]))
        #expect(before.score.value == 81 && before.formulaNote(newest: 2) == nil)
        #expect(SleepDriver.allCases.map { before.driver($0)?.weight } == [0.4, 0.25, 0.25, 0.05, 0.05])
        #expect(SleepDriver.allCases.map { earlier.driver($0)?.weight } == [0.4, 0.2, 0.1, 0.25, 0.05])
        HeraLanguage.$forced.withValue(true) {
            #expect(before.pointsLine?.contains("der Zeitpunkt 25,") == true && earlier.pointsLine?.contains("der Zeitpunkt 10,") == true)
        }
        // The version she has now, but the parts don't lead to the score: no made-up points either.
        #expect(odd.driver(.duration)?.weight == 0)
    }

    @Test func theNeedAddsUpWithoutKnowingWhy() {
        var need = SleepNeedParts(baseMinutes: 480, trainingMinutes: 10, paybackMinutes: 5, goalMinutes: 480)
        let own = need
        need.take(total: 495, base: 480)
        #expect(need == own)
        need.take(total: 470, base: 490)
        #expect(need.totalMinutes == 470 && need.parts == [.init(kind: .base, minutes: 490), .init(kind: .rest, minutes: -20)])
        HeraLanguage.$forced.withValue(true) { #expect(need.summary == "8h 10m Grundbedarf − 20m = 7h 50m" && need.explanation(of: .base).hasPrefix("Von Serena")) }
        need.take(total: 490, base: 490)
        #expect(need.totalMinutes == 490 && need.parts.count == 1)
    }

    @Test func aChartThatEndsEarlierSaysSo() throws {
        // The watch had no power left at four.
        let records = F.night(Self.day - 1) + F.night(Self.day).filter { $0.start < F.at(Self.day, "04:00") }
        let night = try night(Self.fixture(), days: F.days(records))
        #expect(night.chartDiffers && night.wokeUp == F.at(Self.day, "06:49") && night.asleepIntervals.last!.end < night.wokeUp)
    }

    @Test func aNightWithoutSerenaStaysAsItWas() throws {
        let night = try #require(SleepEngine.analyse(days: F.days(F.night(Self.day)), profile: Profile(), timeZone: F.vienna)[Self.day])
        #expect(night.serena == nil && night.need.isSerenas == nil && night.formulaNote(newest: 1) == nil)
        HeraLanguage.$forced.withValue(true) {
            #expect(night.origin(stand: "", isDelivering: false).title == "Der Schlafwert von Serena")
            #expect(night.origin(stand: "", isDelivering: true).text.hasPrefix("Für diese Nacht hat Serena keine Zahl"))
        }
        // Stored before Hera knew Serena's file.
        let stored = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(night)) as? [String: Any])
        #expect(stored["serena"] == nil && (stored["need"] as? [String: Any])?["isSerenas"] == nil)
        #expect(try JSONDecoder().decode(SleepNight.self, from: JSONSerialization.data(withJSONObject: stored)) == night)
        let hers = try self.night(Self.fixture())
        #expect(try JSONDecoder().decode(SleepNight.self, from: JSONEncoder().encode(hers)) == hers)
        HeraLanguage.$forced.withValue(true) { #expect(hers.origin(stand: "heute, 07:05", isDelivering: true).title == "Von Serena, Stand: heute, 07:05") }
    }
}
