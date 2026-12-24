import Foundation
import HeraBase
import HeraBio
import HeraJournal
import HeraSleep
import Testing
@testable import HeraCore

/// Alex, the made-up person of the pictures and the tour: everything the new pages show has to be there, and it has to fit together.
@Suite("Alex, the person of the demo")
struct DemoPersonTests {
    static let now = DemoWorldTests.now, zone = DemoWorldTests.zone
    static var today: DayKey { DayKey(now, timeZone: zone) }

    /// The same way as in the app: the scores of the sister apps first, then one calculation of everything.
    static func calculated(_ now: Date = now, count: Int = DemoWorld.days, withSisters: Bool = true) async throws -> (world: DemoWorld, result: CalculationResult, calculator: DayCalculator) {
        let world = DemoWorld(now: now, timeZone: zone, count: count), store = MemoryDayStore(days: world.health.days, files: world.files)
        if withSisters { try await world.deliver(to: store) }
        let calculator = DayCalculator(store: store)
        return (world, try await calculator.run(from: nil, inputs: inputs(world, now: now)), calculator)
    }

    /// Calculated once for all tests that look at the same afternoon.
    private static let afternoon = Task { try await calculated() }

    static func inputs(_ world: DemoWorld, now: Date) -> CalculationInputs {
        let engine = LabStatusEngine(library: .shared, person: LabPerson(world.person.profile))
        let blood = LabHistory(reports: world.reports, engine: engine).bioAgeValues.map { BioBloodValue(marker: $0.markerId, value: $0.canonical, day: $0.day, isFasting: $0.fasting) }
        var measured: [DayKey: [MetricID: Double]] = [:]
        for entry in world.measurements { measured[entry.day, default: [:]][entry.metric] = entry.value }
        var inputs = CalculationInputs(person: world.person, answers: world.answers, customFactors: [world.customFactor], modes: world.modes, checkIns: world.checkIns,
                                       measurements: measured, strength: world.health.strength, sources: ["theo": now, "finn": now], blood: blood, now: now, timeZone: zone)
        inputs.goals = world.goals
        inputs.runningPrograms = Set(world.running.map(\.program.key))
        return inputs
    }

    @Test("The Health Score has all three pillars, and every app that owns a part is named")
    func score() async throws {
        let (world, result, _) = try await Self.afternoon.value, standing = try #require(result.health.today)
        let value = try #require(standing.value)
        #expect((66...78).contains(value), "\(value)")
        for pillar in HealthPillar.allCases { #expect((50...90).contains(try #require(standing[pillar]?.value)) && standing[pillar]?.influence == 1, "\(pillar)") }
        #expect(standing[.wellbeing]?.value == 66 && standing[.wellbeing]?.source.app == .maria)
        #expect(standing[.calm]?.value == 61 && standing[.calm]?.source.app == .maria)
        #expect(standing[.fitness]?.source.app == .george && standing[.nutrition]?.source.app == .nina)
        // Next to it stands George's own number, never one made of it.
        #expect(result.health.fitness == FitnessState(day: Self.today, score: 74, change: 4))
        // The time with people and in nature comes from Alex's own evening answers.
        for part in [StandingPartID.connection, .nature] { #expect(standing[part]?.source == .hera && standing[part]?.value != nil && (standing[part]?.share ?? 0) > 0, "\(part)") }
        #expect(world.person.name == "Alex")
        // A line long enough for the chart, without a jump.
        let line = try #require(result.health.series[.healthScore]?.dictionary(from: Self.today - 60, to: Self.today))
        #expect(line.count == 61)
        for day in DayKey.range(Self.today - 59, Self.today) { #expect(abs((line[day] ?? 0) - (line[day - 1] ?? 0)) < 5, "\(day.text)") }
    }

    @Test("Three next steps, and one of them belongs to a goal")
    func steps() async throws {
        let (world, result, _) = try await Self.afternoon.value, steps = result.health.steps, goals = world.goals.map(\.title)
        #expect(steps.count == 3, "\(steps.map(\.id))")
        #expect(steps.contains { step in step.goal.map { goals.contains($0.en) } ?? false }, "\(steps.map { "\($0.id) \($0.gain) \($0.goal?.en ?? "-")" })")
        #expect(Set(steps.map(\.part.pillar)).count > 1 && steps[1].part.pillar != steps[0].part.pillar)
        for step in steps { #expect((0.15...12).contains(step.gain), "\(step.id): \(step.gain)") }
    }

    /// The demo is always made for the day it is opened on, so its other days have to look as good.
    @Test("On any other day too", arguments: ["2026-11-03T07:40:00Z", "2027-01-09T15:00:00Z", "2027-04-04T18:00:00Z", "2027-07-14T12:00:00Z"])
    func otherDays(_ moment: String) async throws {
        let now = try #require(ISO8601DateFormatter().date(from: moment)), health = try await Self.calculated(now).result.health, value = try #require(health.today?.value)
        #expect((66...80).contains(value) && HealthPillar.allCases.allSatisfy { health.today?[$0]?.value != nil }, "\(value)")
        #expect(health.steps.count == 3 && health.steps.contains { $0.goal != nil }, "\(health.steps.map(\.id))")
        #expect(Set(health.steps.map(\.part.pillar)).count > 1, "\(health.steps.map(\.id))")
    }

    /// In the afternoon, in the late morning and in the evening: pictures and tours happen at any hour.
    @Test("The energy of the day has a night, a ride and a meditation in it", arguments: ["2026-12-15T14:40:00Z", "2026-12-17T09:30:00Z", "2026-12-20T19:30:00Z"])
    func ribbon(_ moment: String) async throws {
        let now = try #require(ISO8601DateFormatter().date(from: moment)), (_, result, _) = try await Self.calculated(now, count: 60), record = try #require(result.records.last)
        let ribbon = DayRibbon.energy(record, forecast: result.tonight.forecast), kinds = Set(ribbon.phases.filter { !$0.isPlanned }.map(\.kind))
        #expect(kinds.isSuperset(of: [.sleep, .workout, .mindful]), "\(kinds)")
        #expect(ribbon.phases.filter { !$0.isPlanned && $0.kind != .tense }.allSatisfy { $0.end <= now }, "nothing has happened before its time")
        #expect(!ribbon.marks.isEmpty && ribbon.now != nil)
        let ride = try #require(record.workouts.first)
        #expect(ride.kind == .cycling && (record[.mindfulMinutes] ?? 0) >= 10)
        #expect(record.nutrition.score.value != nil || ribbon.now.map { $0.date < record.day.start(in: Self.zone).addingTimeInterval(13 * 3_600) } == true)
    }

    @Test("On a working day the afternoon also has a tense stretch")
    func tense() async throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-12-15T16:00:00Z")), record = try #require(try await Self.calculated(now, count: 60).result.records.last)
        #expect(record.stress.line.compactMap { $0 }.count > 20)
        #expect((record.stress.line.compactMap { $0 }.max() ?? 0) >= 45, "\(record.stress.line.compactMap { $0 }.max() ?? 0)")
    }

    @Test("Dinner stands in the timeline of a day that is over")
    func dinner() async throws {
        let (world, result, _) = try await Self.calculated(count: 60), day = Self.today - 2, book = JournalBook(world.answers)
        guard case .time(let clock)? = book.answer("lastMeal", on: day)?.value else { Issue.record("no last meal"); return }
        #expect((18 * 60...22 * 60 + 30).contains(clock.minutes) && clock.minutes % 5 == 0)
        let timeline = DayTimeline(record: try #require(result.records.first { $0.day == day }), next: result.records.first { $0.day == day + 1 }, lastMeal: clock, now: Self.now)
        #expect(timeline.events.contains { $0.kind == .meal } && timeline.events.contains { $0.kind == .sleep })
        // Late and "late meal" say the same.
        for day in DayKey.range(Self.today - 50, Self.today - 1) {
            guard case .time(let clock)? = book.answer("lastMeal", on: day)?.value else { continue }
            #expect((book.answer("lateMeal", on: day)?.value == .yes) == (clock.minutes > 20 * 60 + 30), "\(day.text): \(clock.text)")
        }
    }

    @Test("The Biological Age has years on both sides")
    func bioAge() async throws {
        let (_, result, _) = try await Self.afternoon.value, age = try #require(result.bioAge.last)
        let years = age.movers().compactMap(\.years)
        #expect(age.hasNumber && years.contains { $0 < -0.1 } && years.filter { $0 > 0.1 }.count > 1, "\(years)")
    }

    @Test("The new answers are plausible, and they move none of the others")
    func answers() {
        let world = DemoWorld(now: Self.now, timeZone: Self.zone, count: 100), days = 99.0
        func count(_ id: String) -> Double { Double(world.answers.filter { $0.factorID == id && $0.value == .yes }.count) / days * 7 }
        #expect((1...3).contains(count("gratitude")) && (0.7...2.3).contains(count("socialTime")) && (0.5...2).contains(count("familyTime")) && (0.7...2.3).contains(count("natureTime")))
        let worthwhile = world.answers.compactMap { answer -> Int? in if answer.factorID == "worthwhile", case .scale(let value) = answer.value { value } else { nil } }
        #expect(worthwhile.count == 99 && worthwhile.allSatisfy { (1...5).contains($0) } && Set(worthwhile).count >= 3)
        // Taken from the version before these questions came.
        let old = ["alcohol", "lateMeal", "magnesium", "readInBed", "screenTime", "sauna", world.customFactor.id, "stressFelt"]
        let texts = world.answers.filter { old.contains($0.factorID) }.suffix(40).map { "\($0.factorID) \($0.value)" }
        #expect(Self.fingerprint(texts) == 11_870_165_516_394_944_818, "\(Self.fingerprint(texts))")
        #expect(world.answers.filter { $0.day == Self.today }.isEmpty, "at three in the afternoon the evening is still open")
    }

    private static func fingerprint(_ texts: [String]) -> UInt64 {
        texts.joined(separator: "|").utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    @Test("The early start of today changes no other day")
    func earlyStart() throws {
        let usual = DemoHealth(count: 40, now: Self.now, timeZone: Self.zone), shown = DemoHealth(count: 40, now: Self.now, timeZone: Self.zone, hasEarlyStart: true)
        #expect(usual.days.dropLast() == shown.days.dropLast() && usual.strength == shown.strength)
        let before = try #require(usual.days.last), after = try #require(shown.days.last)
        #expect(before.workouts.isEmpty && after.workouts.count == 1 && before.sleep == after.sleep && before.hrv == after.hrv && before.totals[.calories] == after.totals[.calories])
        #expect((after.totals[.activeEnergy] ?? 0) > (before.totals[.activeEnergy] ?? 0) && after.totals[.mindfulMinutes] == 10)
        // On Saturday the long run is enough, but the quiet minutes are there.
        let saturday = try #require(ISO8601DateFormatter().date(from: "2026-12-19T14:00:00Z")), day = try #require(DemoHealth(count: 10, now: saturday, timeZone: Self.zone, hasEarlyStart: true).days.last)
        #expect(day.workouts.map(\.kind) == [.running] && day.mindful.count == 1)
    }

    @Test("What Maria, George and Nina deliver looks like their files")
    func sisters() async throws {
        let world = DemoWorld(now: Self.now, timeZone: Self.zone), today = Self.today
        for app in SisterScoreFile.supportedApps {
            let book = try #require(world.sisters.books[app]), look = try #require(world.look(app))
            #expect(try JSONDecoder().decode(SisterScoreBook.self, from: JSONEncoder().encode(book)) == book)
            #expect(book.scores.count > 40 && look.newest.allSatisfy { $0.day == today } && look.writtenAt == Self.now)
            for score in book.scores {
                #expect(score.kind.app == app && (0...100).contains(score.value) && (today - 61...today).contains(score.day))
                #expect(score.parts.allSatisfy { (0...100).contains($0.value) && !$0.title.en.isEmpty && !$0.title.de.isEmpty })
                #expect((score.tip == nil) || (score.day == today && (score.tip?.text.de.count ?? 0) <= SisterScoreFile.tipLength && (score.tip?.url?.scheme ?? app.rawValue) == app.rawValue))
                // The parts add up to the number that stands above them. George's own number also has sleep and body values in it.
                let weight = score.parts.reduce(0) { $0 + $1.weight }
                if app != .george { #expect(abs(score.parts.reduce(0) { $0 + $1.value * $1.weight } / weight - score.value) < 0.11, "\(score.kind) \(score.day.text)") }
            }
        }
        #expect(world.look(.maria)?.newest.map(\.value).sorted() == [61, 66] && world.look(.george)?.fitness?.score == 74 && world.look(.theo) == nil)
        // The same food as Hera sees: never far from her own score, and today isn't finished.
        let own = try await Self.calculated(count: 60, withSisters: false).result.records, hers = try #require(world.sisters.books[.nina]).byDay(.nutrition)
        var distances: [Double] = []
        for record in own.dropLast() { if let a = record.nutrition.score.value, let b = hers[record.day]?.value { distances.append(abs(a - b)) } }
        #expect(distances.count > 25 && (distances.max() ?? 100) < 25, "\(distances.max() ?? -1)")
        #expect(hers[today]?.isRunning == true && hers.values.filter(\.isRunning).count == 1)
    }

    @Test("Several chats and two friends who share")
    func company() throws {
        let chats = DemoChats.all(now: Self.now, timeZone: Self.zone)
        #expect(chats.count >= 3 && chats.allSatisfy { ($0.lastAt) <= Self.now && $0.chat.messages.count >= 2 } && Set(chats.map(\.id)).count == chats.count)
        let friends = try DemoCircle.friends(ownName: "Alex", sender: UUID(), now: Self.now, timeZone: Self.zone, crypto: ToyCrypto())
        #expect(friends.filter { $0.card?.state == .sharing }.count == 2)
    }
}
