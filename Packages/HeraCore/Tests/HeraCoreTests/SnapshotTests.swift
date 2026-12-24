import Foundation
import Testing
@testable import HeraCore

@Suite("Snapshot for watch and widgets")
struct SnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_773_140_400)

    @Test("Survives the trip to the watch and back")
    func roundTrip() throws {
        let sample = HeraSnapshot.sample(now: now)
        #expect(HeraSnapshot(message: sample.message) == sample)
        #expect(HeraSnapshot(message: ["snapshot": Data("x".utf8)]) == nil)
        let actions: [WatchAction] = [
            .answer(day: DayKey(now), factor: "alcohol", value: 2, at: now), .answer(day: DayKey(now), factor: "alcohol", value: nil, at: now),
            .mark(day: DayKey(now), program: "p", item: "i", isDone: true, at: now), .mindful(start: now, end: now + 300), .refresh,
        ]
        for action in actions { #expect(WatchAction(message: action.message) == action) }
    }

    /// At 00:30 the journal still asks about the evening before, while the scores belong to the new day.
    @Test("Questions know their own day, also in a snapshot of an older version")
    func questionsDay() throws {
        var sample = HeraSnapshot.sample(now: now)
        #expect(sample.questionsDay == nil)
        let old = try JSONDecoder().decode(HeraSnapshot.self, from: JSONEncoder().encode(sample))
        #expect(old == sample)
        sample.questionsDay = sample.day - 1
        #expect(HeraSnapshot(message: sample.message)?.questionsDay == sample.day - 1 && !sample.looksLike(old))
        var moment = MomentTests.moment()
        moment.questionsDay = moment.day - 1
        #expect(moment.snapshot(persona: .hera()).questionsDay == moment.day - 1)
    }

    @Test("How much of Hera is wanted travels to the watch, and nothing breaks without it")
    func presence() throws {
        let sample = HeraSnapshot.sample(now: now)
        #expect(sample.presenceRaw == nil && sample.presence == .compact, "A snapshot of an older version")
        var quiet = sample
        quiet.presence = .quiet
        #expect(HeraSnapshot(message: quiet.message)?.presence == .quiet)
        #expect(!quiet.looksLike(sample), "Otherwise the watch would never hear of it")
        #expect(quiet.forWidgets.looksLike(sample.forWidgets), "No widget has to be drawn again for it")
        quiet.presence = .compact
        #expect(quiet.looksLike(sample))
        quiet.presenceRaw = "a word of a later version"
        #expect(HeraSnapshot(message: quiet.message)?.presence == .compact)
        #expect(MomentTests.moment().snapshot(persona: .hera(), presence: .full).presence == .full)
    }

    @Test("Stays small enough for a WatchConnectivity message")
    func size() throws {
        #expect(try JSONEncoder().encode(HeraSnapshot.sample(now: now)).count < 30_000)
    }

    @Test("Yesterday's scores never show as today's")
    func stale() {
        let sample = HeraSnapshot.sample(now: now)
        #expect(sample.result(.recovery, at: now).rounded == 68)
        #expect(sample.result(.recovery, at: now + 86_400).value == nil)
        #expect(sample.energyNow(at: now + 86_400) == nil)
    }

    @Test("Energy moves along the curve between two messages")
    func energyNow() {
        let start = DayKey(now).start()
        var sample = HeraSnapshot.sample(now: now)
        sample.energy = [.init(date: start + 36_000, value: 60), .init(date: start + 39_600, value: 50)]
        #expect(sample.energyNow(at: start + 37_800) == 55)
        #expect(sample.energyNow(at: start + 50_000) == 50)
        #expect(sample.energyNow(at: start) == nil)
    }

    @Test("The made-up day says one number for energy, on the ring and on the curve", arguments: [8.0, 13, 22])
    func sampleEnergy(_ hour: Double) throws {
        let moment = DayKey(now).start() + hour * 3_600, sample = HeraSnapshot.sample(now: moment)
        #expect(sample.result(.energy, at: moment).value == sample.energyNow(at: moment))
        let bed = try #require(sample.bedtime)
        #expect(sample.energy.last?.date == bed && sample.plan.allSatisfy { ($0.time ?? bed) < bed })
        let recovery = try #require(sample.score(.recovery))
        #expect(recovery.reasons.map(\.effect).reduce(60, +) == recovery.result.value, "The reasons add up, as on the page")
    }

    @Test("The made-up day has everything a page of the watch draws")
    func samplePhases() throws {
        let noon = DayKey(now).start() + 14 * 3_600, sample = HeraSnapshot.sample(now: noon), ribbon = DayRibbon(snapshot: sample, now: noon)
        #expect(ribbon.phases.map(\.kind) == [.sleep, .mindful, .sleep] && ribbon.phases.map(\.isPlanned) == [false, false, true])
        #expect(ribbon.pieces.compactMap(\.phase?.kind) == [.sleep, .mindful] && ribbon.pieces.last?.isForecast == true)
        let health = try #require(sample.health)
        let parts: [Double] = [health.body, health.mind, health.soul].map { Double($0 ?? 0) }, weights: [Double] = HealthPillar.allCases.map(\.weight)
        let total: Double = zip(weights, parts).reduce(0) { $0 + $1.0 * $1.1 } / 100
        #expect(health.value == Int(total.rounded()))
        #expect(sample.forWidgets.health == health && sample.forWidgets.phases == nil)
    }

    @Test("Widgets reload only when something visible changed")
    func looks() {
        let sample = HeraSnapshot.sample(now: now)
        var other = sample
        other.updatedAt += 600
        other.scores[1].result.value = 68.3
        #expect(sample.looksLike(other))
        other.scores[1].result.value = 69
        #expect(!sample.looksLike(other))
        #expect(!sample.looksLike(nil))
    }

    @Test("A new time in the plan, another target and another step are visible too")
    func looksAtPlan() {
        let sample = HeraSnapshot.sample(now: now)
        func changed(_ change: (inout HeraSnapshot) -> Void) -> Bool {
            var other = sample
            change(&other)
            return !sample.looksLike(other)
        }
        #expect(changed { $0.plan[0].time? += 7_200 })
        #expect(changed { $0.plan[0].minutes = 10 })
        #expect(changed { $0.strainTarget = 40...55 })
        #expect(changed { $0.questions[0].step = 0.5 })
        #expect(changed { $0.bedtime? += 900 })
        // The widgets' file keeps whole seconds only.
        #expect(!changed { $0.bedtime? += 0.4; $0.plan[0].time? += 0.4 })
    }

    @Test("The folder other apps can read gets only what a widget shows")
    func forWidgets() {
        var sample = HeraSnapshot.sample(now: now)
        sample.questionsDay = sample.day
        let shared = sample.forWidgets
        #expect(shared.questions.isEmpty && shared.questionsDay == nil && shared.bedtime == nil && shared.strainTarget == nil)
        #expect(shared.scores.allSatisfy { $0.reasons.count <= 1 && $0.result.low == nil && $0.result.high == nil })
        #expect(shared.score(.recovery)?.reasons.first == sample.score(.recovery)?.reasons.first)
        #expect(shared.plan == sample.plan && shared.energy == sample.energy && shared.headline == sample.headline)
        // The check-in is an answer of the journal: its name may stand on the widget, how somebody feels may not.
        guard let recovery = sample.scores.firstIndex(where: { $0.id == .recovery }) else { Issue.record("No recovery"); return }
        sample.scores[recovery].reasons.insert(.init(id: "checkIn", title: "Check-in", detail: "4,2/5 · sonst 3,8/5", effect: 8), at: 0)
        #expect(sample.forWidgets.score(.recovery)?.reasons == [.init(id: "checkIn", title: "Check-in", detail: "", effect: 0)])
        for flag in [FatigueFlag(day: sample.day, checkIn: 2), FatigueFlag(day: sample.day, loadRatio: 1.5, checkIn: 2)] {
            var tired = sample
            tired.insight = flag.text
            #expect(tired.forWidgets.insight.contains("HRV") && !tired.forWidgets.insight.contains(FatigueFlag.ratedLow))
            #expect(HeraSnapshot.sentences(tired.forWidgets.insight).count == HeraSnapshot.sentences(flag.text).count - 1)
        }
        sample.questions[0].answer = 2
        #expect(sample.forWidgets.looksLike(shared), "An answer in the journal is no reason to draw the widgets again")
    }

    @Test("The first plus gives the usual amount, every other tap one step")
    func amounts() {
        var question = HeraSnapshot.Question(id: "caffeine", title: "Caffeine", symbol: "cup.and.saucer", step: 20, start: 80, unit: "mg")
        #expect(question.stepped(up: false) == 0)
        for expected in [80.0, 100, 120] {
            question.answer = question.stepped(up: true)
            #expect(question.answer == expected)
        }
        question.answer = 10
        #expect(question.stepped(up: false) == 0)
    }

    @Test("What was tapped on the wrist stays until the iPhone knows it")
    func applying() {
        var sample = HeraSnapshot.sample(now: now)
        sample.questionsDay = sample.day - 1
        let item = sample.plan[0], day = sample.day
        let actions: [WatchAction] = [
            .answer(day: day - 1, factor: "alcohol", value: 2, at: now + 20), .answer(day: day - 1, factor: "alcohol", value: 1, at: now + 10),
            .answer(day: day, factor: "lateMeal", value: 1, at: now + 10), .mark(day: day, program: item.program, item: item.key, isDone: true, at: now + 5),
            .mark(day: day - 1, program: item.program, item: item.key, isDone: false, at: now + 30), .answer(day: day - 1, factor: "gone", value: 1, at: now), .refresh,
        ]
        let result = sample.applying(actions)
        #expect(result.questions[0].answer == 2, "The later tap counts, whatever order they come in")
        #expect(result.questions[1].answer == 0 && result.plan[0].isDone, "Another day is another question")
        #expect(result.applying(actions) == result)
        #expect(sample.applying([]) == sample)
    }

    @Test("Deleting reaches the watch as its own message")
    func erase() {
        let message = HeraSnapshot.eraseMessage(at: now)
        #expect(HeraSnapshot.erasedAt(in: message) == now)
        #expect(HeraSnapshot(message: message) == nil && WatchAction(message: message) == nil)
        #expect(HeraSnapshot.erasedAt(in: HeraSnapshot.sample(now: now).message) == nil)
    }
}
