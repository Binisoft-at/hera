import Foundation
import Testing
@testable import HeraCore

@Suite("The page of a running session")
struct SessionDisplayTests {
    private let zero = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: Double) -> Date { zero.addingTimeInterval(seconds) }

    private func step(_ title: String, _ kind: StepKind, seconds: Double? = nil, count: Int? = nil, breath: String? = nil, metric: MetricID? = nil, say: String = "", bell: BellRule? = nil,
                      group: String = "", rounds: Int? = nil) -> ProgramStep {
        ProgramStep(key: title.lowercased(), kind: kind, title: title, seconds: seconds, count: count, group: group, rounds: rounds, breath: breath.flatMap { BreathPattern(code: $0) },
                    metric: metric, guide: GuideSettings(say: say, bell: bell))
    }

    private func session(_ steps: [ProgramStep], activity: SessionKind? = nil) -> ProgramItem {
        ProgramItem(key: "s", kind: .session, title: "Session", activity: activity, steps: steps)
    }

    private func guide(_ item: ProgramItem) -> AudioGuide { AudioGuide(item: item) }

    /// Runs a cursor like the app does: ten times a second, every clip takes `voice` seconds.
    private func listen(_ item: ProgramItem, voice: Double, until end: Double) -> (heard: [(Double, GuideCursor.Action)], cursor: GuideCursor) {
        var cursor = GuideCursor(guide(item).segments[0]), heard: [(Double, GuideCursor.Action)] = [], silentAt = 0.0
        for tick in 0...Int(end * 10) {
            let now = Double(tick) / 10
            for action in cursor.advance(to: now, isSpeaking: now < silentAt) {
                heard.append((now, action))
                if case .say = action { silentAt = now + voice }
            }
        }
        return (heard, cursor)
    }

    @Test("First the bell, then the voice, then the breath")
    func order() throws {
        let item = session([step("Breathe", .breathe, seconds: 30, breath: "4-0-6-0", say: "Follow the circle.", bell: BellRule(atStart: true, atEnd: true, every: nil))])
        let (heard, cursor) = listen(item, voice: 3, until: 34)
        #expect(heard.first?.0 == 0 && heard.first?.1 == .bell)
        guard case .say(let clip)? = heard.dropFirst().first?.1 else { Issue.record("no voice"); return }
        #expect(clip.text == "Follow the circle.")
        #expect(abs((heard[1].0) - 1.6) < 0.11)
        let explained = try #require(cursor.explainedAt)
        #expect(abs(explained - 4.7) < 0.15)
        let breaths = heard.compactMap { entry -> (Double, BreathPhase, Bool)? in if case .breath(let phase, let spoken) = entry.1 { (entry.0, phase, spoken) } else { nil } }
        #expect(breaths.map(\.1).prefix(4) == [.inhale, .exhale, .inhale, .exhale])
        #expect(breaths.map(\.2).prefix(6) == [true, true, true, true, false, false])
        #expect(abs(breaths[1].0 - explained - 4) < 0.11 && abs(breaths[2].0 - explained - 10) < 0.11)
        #expect(cursor.breath(at: explained - 1) == nil)
        #expect(cursor.breath(at: explained + 5)?.phase == .exhale)
        var leaving = cursor
        #expect(leaving.leave() == [.bell])
        #expect(leaving.breath(at: explained + 5) == nil && leaving.advance(to: 100, isSpeaking: false).isEmpty)
    }

    @Test("The voice may take longer than expected; pauses and counting keep their time")
    func pauses() {
        let item = session([step("Listen", .audio, say: "Lie down. [pause 5s] Now count. [count 3 every 4s]")])
        let (heard, cursor) = listen(item, voice: 2, until: 40)
        let said = heard.compactMap { entry -> (Double, String)? in if case .say(let clip) = entry.1 { (entry.0, clip.text) } else { nil } }
        #expect(said.map(\.1).prefix(2) == ["Lie down.", "Now count."] && said.count == 5)
        #expect(said[1].0 - said[0].0 >= 7)
        #expect(abs(said[3].0 - said[2].0 - 4) < 0.15 && abs(said[4].0 - said[3].0 - 4) < 0.15)
        #expect(cursor.isExplained && cursor.caption == nil)
    }

    @Test("A step without sound is explained at once; one with breathing in its text is not")
    func explained() {
        #expect(GuideCursor(guide(session([step("Rest", .rest, seconds: 30)])).segments[0]).explainedAt == 0)
        let inner = session([step("Listen", .audio, say: "Breathe. [breathe 4-0-6-0 x2] Good.")])
        var cursor = GuideCursor(guide(inner).segments[0])
        _ = cursor.advance(to: 0, isSpeaking: false)
        _ = cursor.advance(to: 2, isSpeaking: false)
        #expect(!cursor.isExplained && cursor.breath(at: 3)?.phase == .inhale)
        _ = cursor.advance(to: 22, isSpeaking: false)
        #expect(cursor.caption == "Good.")
    }

    @Test("Closed and opened again, the guide goes on where it was")
    func goesOn() throws {
        let item = session([step("Listen", .audio, seconds: 300, say: "Lie down. [pause 60s] Feel your feet. [pause 60s] Get up.", bell: BellRule(atStart: true, atEnd: true, every: 30))])
        let segment = guide(item).segments[0]
        /// Runs from `start` until something is said, and tells what was heard on the way.
        func next(_ cursor: inout GuideCursor, from start: Double) -> (bells: Int, text: String?) {
            var bells = 0
            for tick in 0...3_000 {
                for action in cursor.advance(to: start + Double(tick) / 10, isSpeaking: false) {
                    if action == .bell { bells += 1 }
                    if case .say(let clip) = action { return (bells, clip.text) }
                }
            }
            return (bells, nil)
        }
        var cursor = GuideCursor(segment)
        #expect(next(&cursor, from: 0).text == "Lie down.")
        // In the middle of the first pause.
        _ = cursor.advance(to: 45, isSpeaking: false)
        _ = cursor.advance(to: 45.1, isSpeaking: false)
        let data = try JSONEncoder().encode(cursor.place)
        var later = GuideCursor(segment, at: try JSONDecoder().decode(GuideCursor.Place.self, from: data), elapsed: 45.1)
        let heard = next(&later, from: 45.1)
        #expect(heard.text == "Feel your feet." && heard.bells <= 3, "No bell of the past, and not the first sentence again")
        // In the middle of a sentence it is said once more.
        var again = GuideCursor(segment, at: later.place, elapsed: 110)
        #expect(next(&again, from: 110).text == "Feel your feet.")
        // A step that has only begun starts as usual.
        var fresh = GuideCursor(segment, at: GuideCursor(segment).place, elapsed: 0)
        #expect(fresh.advance(to: 0, isSpeaking: false) == [.bell])
    }

    @Test("Going on in the middle of a breathing step doesn't make it longer")
    func goesOnBreathing() throws {
        let item = session([step("Breathe", .breathe, seconds: 60, breath: "4-0-6-0", say: "Follow the circle.")])
        var (_, cursor) = listen(item, voice: 3, until: 25)
        let explained = try #require(cursor.explainedAt), breath = try #require(cursor.breath(at: 25))
        var later = GuideCursor(guide(item).segments[0], at: cursor.place, elapsed: 25)
        #expect(later.explainedAt == explained && later.breath(at: 25) == breath)
        #expect(later.advance(to: 25, isSpeaking: false) == [.breath(breath.phase, isSpoken: false)])
        _ = cursor.leave()
        #expect(GuideCursor(guide(item).segments[0], at: cursor.place, elapsed: 60).breath(at: 60) == nil)
    }

    @Test("Words about a step")
    func words() throws {
        let sets = session([step("Squats", .count, count: 12, group: "a", rounds: 3), step("Break", .rest, seconds: 90, group: "a")], activity: .activity(.strength))
        let steps = RunStep.steps(of: sets)
        #expect(steps.count == 5)
        #expect(sets.roundText(steps[2]) == "Set 2 of 3")
        #expect(steps[0].amountText == "12 ×")
        #expect(steps[1].amountText == PlanDuration.text(90))
        #expect(HeraLanguage.$forced.withValue(true) { sets.roundText(steps[2]) } == "Satz 2 von 3")
        #expect(sets.ticksBeforeEnd(of: steps[1]) && !sets.ticksBeforeEnd(of: steps[0]))
        let calm = session([step("", .breathe, seconds: 60, breath: "4-7-8")], activity: .breathing)
        let first = RunStep.steps(of: calm)[0]
        #expect(first.headline == StepKind.breathe.title)
        #expect(first.amountText?.contains("·") == true)
        #expect(!calm.ticksBeforeEnd(of: first) && calm.roundText(first) == nil)
        #expect(calm.isMindful && !sets.isMindful)
        #expect(session([step("Breathe", .breathe, seconds: 60)]).isMindful && !session([step("Go", .timer, seconds: 60)], activity: .activity(.running)).isMindful)
    }

    @Test("Bars for few and for many steps")
    func bars() {
        var run = SessionRun(item: session([step("A", .timer, seconds: 10), step("B", .timer, seconds: 20)]), language: .english)
        #expect(SessionDisplay.bars(run, at: zero) == [0, 0])
        _ = run.start(zero)
        #expect(SessionDisplay.bars(run, at: at(5)) == [0.5, 0])
        _ = run.tick(at(15))
        #expect(SessionDisplay.bars(run, at: at(15)) == [1, 0.25])
        _ = run.finish(at(16))
        #expect(SessionDisplay.bars(run, at: at(16)) == [1, 1])
        let many = SessionRun(item: session((0..<50).map { step("S\($0)", .timer, seconds: 10) }), language: .english)
        #expect(SessionDisplay.bars(many, at: zero).count == 16)
        #expect(SessionDisplay.timeLeft(20) == "Almost done" && SessionDisplay.timeLeft(.infinity) == "Almost done")
        #expect(SessionDisplay.timeLeft(70) == "About 1 min left" && SessionDisplay.timeLeft(720).contains("12"))
    }

    @Test("Typed values", arguments: [("81,5", MetricID.weight, 81.5), ("81.5", .weight, 81.5), (" 1 200 ", .steps, 1_200), ("-3", .weight, nil), ("abc", .weight, nil), ("", .weight, nil),
                                      ("nan", .weight, nil), ("99999999999999", .steps, nil)] as [(String, MetricID, Double?)])
    func typed(_ text: String, _ metric: MetricID, _ value: Double?) { #expect(SessionDisplay.value(text, for: metric) == value) }

    @Test("A number survives the field it is typed in")
    func field() {
        for isGerman in [true, false] {
            HeraLanguage.$forced.withValue(isGerman) {
                #expect(SessionDisplay.value(SessionDisplay.typed(81.5, for: .weight), for: .weight) == 81.5)
                #expect(SessionDisplay.value(SessionDisplay.typed(4_200, for: .steps), for: .steps) == 4_200)
            }
        }
        for metric in MetricID.allCases { #expect(SessionDisplay.change(for: metric) > 0) }
    }

    @Test("The last page counts what was really done")
    func summary() throws {
        let weigh = step("Weigh", .measure, metric: .weight), ask = step("How was it?", .question)
        var run = SessionRun(item: session([step("Squats", .count, count: 10), step("Breathe", .breathe, seconds: 50, breath: "4-0-6-0"), weigh, ask]), language: .english)
        _ = run.start(zero)
        run.count(12)
        _ = run.next(at(60))
        _ = run.tick(at(115))
        run.measure(80)
        _ = run.next(at(120))
        run.answer("Good")
        _ = run.next(at(130))
        let summary = SessionSummary(run)
        #expect(summary.facts.map(\.id) == ["time", "steps", "reps", "breaths"])
        #expect(summary.facts[1].value == "4 of 4" && summary.facts[2].value == "12" && summary.facts[3].value == "5")
        #expect(summary.answers.map(\.value) == [MetricID.weight.text(80), "Good"])
    }
}
