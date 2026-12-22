import Foundation
import HeraBase
import Testing
@testable import HeraPrograms

private func item(_ rows: String...) -> ProgramItem {
    let text = "type,key,title,kind,duration,count,group,rounds,breath,metric,options,say,bell,program\nsession,s,S,,,,,,,,,,,none\n" + rows.joined(separator: "\n")
    return HeraFileImporter.read(text).file.sessions[0]
}

private let zero = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ seconds: Double) -> Date { zero.addingTimeInterval(seconds) }

@Suite("Running a session")
struct SessionTests {
    private let intervals = item("step,,Warm up,timer,60s", "step,,Hard,timer,240s,,a,3", "step,,Easy,rest,180s,,a", "step,,Cool down,timer,120s")

    @Test("Groups are written out, the last pause is left out")
    func groups() {
        let steps = RunStep.steps(of: intervals, language: .english)
        #expect(steps.map(\.step.title) == ["Warm up", "Hard", "Easy", "Hard", "Easy", "Hard", "Cool down"])
        #expect(steps.map(\.round) == [nil, 1, 1, 2, 2, 3, nil])
        #expect(intervals.plannedSeconds == 1_260)
    }

    @Test("It goes on by itself, without drift")
    func ticks() {
        var run = SessionRun(item: intervals, language: .english)
        #expect(run.start(zero) == [.step(0)])
        #expect(run.tick(at(59.5)).isEmpty)
        #expect(run.remaining(at(59.5)) == 0.5)
        #expect(run.stepProgress(at(30)) == 0.5)
        #expect(run.tick(at(61)) == [.step(1)])
        // One second of the interval is over already.
        #expect(run.remaining(at(61)) == 239)
        // The app slept: four steps are over at once.
        #expect(run.tick(at(910)) == [.step(2), .step(3), .step(4), .step(5)])
        #expect(run.remaining(at(910)) == 230)
        #expect(run.tick(at(5_000)) == [.step(6), .finished])
        #expect(run.endedAt == at(1_260))
        #expect(run.result == .done)
        #expect(run.activeSeconds == 1_260)
        #expect(run.tick(at(6_000)).isEmpty)
    }

    @Test("Pause, resume, next, previous")
    func control() {
        var run = SessionRun(item: intervals, language: .english)
        _ = run.start(zero)
        run.pause(at(20))
        #expect(run.remaining(at(500)) == 40)
        #expect(run.tick(at(500)).isEmpty)
        run.resume(at(500))
        #expect(run.tick(at(540)) == [.step(1)])
        #expect(run.next(at(560)) == [.step(2)])
        #expect(!run.completed.contains(1))
        #expect(run.previous(at(561)) == [.step(1)])
        #expect(run.previous(at(600)) == [.step(1)])
        #expect(run.elapsed(at(600)) == 0)
        #expect(run.finish(at(700)) == [.finished])
        #expect(run.result == nil)
        #expect(run.next(at(800)).isEmpty)
    }

    @Test("A clock that is set back doesn't break it")
    func clockBack() {
        var run = SessionRun(item: intervals, language: .english)
        _ = run.start(zero)
        #expect(run.elapsed(at(-100)) == 0)
        #expect(run.tick(at(-100)).isEmpty)
        run.pause(at(-100))
        #expect(run.activeSeconds == 0)
    }

    @Test("Repetitions, answers and checks end in the mark, measured values stay on the device")
    func input() throws {
        let session = item("step,,Squats,count,,10,a,2", "step,rate,How hard?,question,,,,,,,easy; ok; hard", "step,,Weigh,measure,,,,,,weight", "step,,Bag packed,check")
        var run = SessionRun(item: session, language: .english)
        _ = run.start(zero)
        #expect(run.remaining(at(10)) == nil)
        #expect(run.count(8) == 8)
        #expect(run.count(-20) == 0)
        run.count(9)
        _ = run.next(at(30))
        run.count(10)
        _ = run.next(at(60))
        run.answer("ok")
        _ = run.next(at(70))
        run.measure(.nan)
        run.measure(81.5)
        _ = run.next(at(80))
        #expect(run.next(at(90)) == [.finished])
        #expect(run.result == .done)
        #expect(run.measurements(on: day("2027-01-04")).map(\.value) == [81.5])
        let planned = PlannedItem(item: session, program: "p", day: day("2027-01-04"), slot: 0, time: .anytime, minute: nil, waitsForWorkout: false, state: .open)
        let mark = try #require(run.mark(for: planned))
        #expect(mark.answers == ["s1": "9", "s1#2": "10", "rate": "ok"] && mark.value == nil)
        #expect(mark.seconds == 90)
    }

    @Test("Breathing begins after the voice, the circle follows the clock")
    func breathing() throws {
        let session = item("step,,Breathe,breathe,60s,,,,4-0-6-0,,,Breathe in through your nose and out through your mouth.")
        var run = SessionRun(item: session, language: .english)
        _ = run.start(zero)
        let step = try #require(run.current)
        #expect(step.leadIn > 3 && step.leadIn < 8)
        #expect(step.seconds == step.leadIn + 60)
        #expect(run.breath(at(1)) == nil)
        #expect(run.breath(at(step.leadIn + 2))?.phase == .inhale)
        #expect(run.breath(at(step.leadIn + 5))?.phase == .exhale)
        // The real voice takes longer than estimated.
        run.speechTakes(9, step: 0)
        #expect(run.current?.seconds == 69)
        #expect(run.breath(at(8)) == nil)
    }

    @Test("It survives a restart of the app")
    func restart() throws {
        var run = SessionRun(item: intervals, language: .english)
        _ = run.start(zero)
        _ = run.tick(at(100))
        var again = try JSONDecoder().decode(SessionRun.self, from: JSONEncoder().encode(run))
        #expect(again == run)
        #expect(again.tick(at(300)) == [.step(2)])
    }

    @Test("Sessions without steps: a length, a script, or just a tap")
    func withoutSteps() {
        #expect(RunStep.steps(of: ProgramItem(key: "a", kind: .session, title: "A", seconds: 600), language: .english).map(\.seconds) == [600])
        #expect(RunStep.steps(of: ProgramItem(key: "a", kind: .session, title: "A"), language: .english).map(\.seconds) == [nil])
        let script = ProgramItem(key: "a", kind: .session, title: "A", guide: GuideSettings(say: "Hello. [pause 10s] Goodbye."))
        #expect(RunStep.steps(of: script, language: .english).first?.step.kind == .audio)
        #expect((script.plannedSeconds ?? 0) > 10)
        #expect(ProgramItem(key: "a", kind: .habit, title: "A").plannedSeconds == nil)
    }

    @Test("Shorter: fewer rounds, but an interval stays an interval")
    func shorter() throws {
        let short = try #require(intervals.shortened(by: 0.5)).item
        #expect(short.steps.map(\.seconds) == [30, 240, 180, 60])
        #expect(short.steps[1].rounds == 2)
        #expect(ProgramItem(key: "a", kind: .session, title: "A", seconds: 12).shortened(by: 0.9)?.item.seconds == 10)
        #expect(intervals.shortened(by: 5)?.item.steps[1].rounds == 1)
    }

    @Test("Random taps never break the run")
    func random() {
        var dice = Dice(state: 11)
        for _ in 0..<200 {
            var run = SessionRun(item: intervals, language: .english), now = 0.0
            _ = run.start(zero)
            for _ in 0..<60 {
                now += Double.random(in: 0...400, using: &dice)
                switch Int.random(in: 0...7, using: &dice) {
                case 0: run.pause(at(now))
                case 1: run.resume(at(now))
                case 2: _ = run.next(at(now))
                case 3: _ = run.previous(at(now))
                case 4: run.count(3)
                default: _ = run.tick(at(now))
                }
                #expect(run.steps.indices.contains(run.index))
                #expect(run.activeSeconds <= now + 0.001)
                #expect((run.remaining(at(now)) ?? 0) >= 0 && run.elapsed(at(now)) >= 0)
                #expect(run.remainingInSession(at(now)) >= 0)
            }
        }
    }
}

@Suite("Breathing patterns")
struct BreathTests {
    @Test("Notations", arguments: [("4-7-8", "4-7-8-0"), ("4-4-4-4", "4-4-4-4"), ("5.5-5.5", "5.5-0-5.5-0"), ("5,5-5,5", "5.5-0-5.5-0"), ("2+1-0-6-0", "2+1-0-6-0"),
                                   ("4–0–6–0", "4-0-6-0"), ("in 4, hold 7, out 8", "4-7-8-0"), ("ein 4 aus 6", "4-0-6-0"), ("6", "6-0-6-0")])
    func notations(_ pair: (String, String)) {
        #expect(BreathPattern(code: pair.0)?.code == pair.1)
    }

    @Test("Nonsense is refused", arguments: ["", "0-0-0-0", "40-40", "a-b", "4-4-4-4-4", "nan-4", "0.2-4"])
    func nonsense(_ text: String) { #expect(BreathPattern(code: text) == nil) }

    @Test("Where the breath is")
    func moments() throws {
        let box = try #require(BreathPattern(code: "4-4-4-4"))
        #expect(box.cycleSeconds == 16 && box.breathsPerMinute == 3.75)
        #expect(box.moment(at: 0).phase == .inhale)
        #expect(box.moment(at: 0).fullness == 0)
        #expect(box.moment(at: 4).phase == .holdIn)
        #expect(box.moment(at: 10).phase == .exhale)
        #expect(abs(box.moment(at: 10).fullness - 0.5) < 1e-9)
        #expect(box.moment(at: 17).cycle == 1)
        #expect(box.moment(at: 17).secondsLeft == 3)
        #expect(box.moment(at: .nan).phase == .inhale && box.moment(at: -3).phase == .inhale)
        #expect(box.title == "In 4, hold 4, out 4, rest 4")
        #expect(german { box.title } == "Ein 4, halten 4, aus 4, ruhen 4")
    }

    @Test("When the wrist gets a tap")
    func changes() throws {
        let slow = try #require(BreathPattern(inhale: 4, exhale: 6)), taps = slow.changes(until: 60)
        #expect(taps.map(\.seconds).prefix(4) == [0, 4, 10, 14] && taps.count == 12)
        #expect(taps.map(\.phase).prefix(3) == [.inhale, .exhale, .inhale])
        #expect(taps.allSatisfy { slow.moment(at: $0.seconds + 0.01).phase == $0.phase })
        #expect(slow.changes(until: 0).isEmpty && slow.changes(until: .nan).isEmpty)
    }
}
