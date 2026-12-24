import Foundation
import HeraBase
@testable import HeraBuddy

/// The same numbers on every run.
struct Random: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func double(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &self) }
    mutating func chance(_ p: Double) -> Bool { double(0...1) < p }
}

/// Made-up people on made-up days.
enum Sample {
    static let day = DayKey(year: 2026, month: 12, day: 22)
    static func clock(_ text: String) -> ClockTime { ClockTime(text) ?? ClockTime(minutes: 0) }

    static let labels: (String) -> LocalText? = { ["rhythm": LocalText("Sleep rhythm", "Schlafrhythmus"), "debt": LocalText("Sleep debt", "Schlafschuld")][$0] }

    static func recovery(_ value: Double = 74, state: ScoreState = .ready) -> ScoreResult {
        ScoreResult(kind: .recovery, value: value, state: state, drivers: [
            ScoreDriver(id: "hrv", metric: .hrv, value: 58.4, typical: 52.5, effect: 8, weight: 0.5),
            ScoreDriver(id: "sleep", metric: .sleepScore, value: 71, typical: 80, effect: -5, weight: 0.2),
            ScoreDriver(id: "secret", value: 3, effect: 9),
            ScoreDriver(id: "oxygen", metric: .oxygen, effect: -20, isAvailable: false),
        ], engine: "test.v1")
    }

    static func facts() -> [BuddyFact] {
        var facts = HeraFacts.score(recovery(), day: day, driverLabel: labels)
        facts += HeraFacts.score(ScoreResult(kind: .sleep, value: 84.4, state: .ready, engine: "t"), day: day)
        facts += HeraFacts.score(ScoreResult(kind: .strain, value: 22.3, state: .provisional, engine: "t"), day: day)
        facts += HeraFacts.score(ScoreResult(kind: .stress, value: 28, state: .provisional, engine: "t"), day: day)
        facts += HeraFacts.score(ScoreResult(kind: .energy, value: 48, state: .provisional, engine: "t"), day: day)
        facts += HeraFacts.score(.missing(.nutrition, .noFoodLogged, engine: "t"), day: day)
        facts += [HeraFacts.metric(.timeAsleep, 452, day: day, typical: 415), HeraFacts.metric(.hrv, 58.4, day: day, low: 44, high: 62),
                  HeraFacts.metric(.restingHeartRate, 54, day: day, low: 50, high: 58), HeraFacts.metric(.respiratoryRate, 14.2, day: day, low: 13, high: 16),
                  HeraFacts.metric(.steps, 8_412, day: day), HeraFacts.metric(.sleepBank, -3.2, day: day), HeraFacts.metric(.caffeine, 160, day: day)]
        facts.append(HeraFacts.strainTarget(low: 46, high: 78, day: day))
        facts += HeraFacts.tonight(bedtime: clock("22:45"), windDown: clock("22:00"), needMinutes: 490, day: day)
        facts.append(HeraFacts.caffeineCutoff(clock("14:22"), day: day))
        facts += HeraFacts.plan([HeraPlanItem(id: "s1", title: "Evening stretch", time: clock("19:30"), minutes: 20, isSession: true),
                                 HeraPlanItem(id: "t1", title: "Call the bank", isHealthData: false)], day: day)
        facts.append(HeraFacts.journalOpen(3, day: day))
        return facts
    }

    static func context(_ screen: BuddyScreen = .home, at time: String = "08:00", german: Bool = false, tone: BuddyTone = .calm,
                        facts: [BuddyFact] = Sample.facts(), day: DayKey = Sample.day) -> BuddyContext {
        BuddyContext(screen: screen, day: day, time: clock(time), facts: facts, isGerman: german, persona: .hera(tone))
    }

    /// Anything between "nothing known" and "everything known", with odd values in between.
    static func random(_ random: inout Random) -> BuddyContext {
        let day = DayKey(number: 20_000 + Int(random.double(0...1_500)))
        var facts: [BuddyFact] = []
        for kind in ScoreKind.allCases where random.chance(0.8) {
            let value = random.double(0...100)
            let states: [ScoreState] = [.ready, .provisional, .calibrating(have: 5, need: 14), .partial(missing: ["hrv"]), .partial(missing: ["zzz"]),
                                        .tooEarly(have: 2, need: 4), .noData(.noSleep), .noData(.noHeartRate), .noData(.nothingRecorded), .noData(.notEnoughHistory), .noData(.nightRunning), .noData(.fewQuietHours)]
            let state = states[Int(random.double(0...Double(states.count) - 0.001))]
            let drivers = [ScoreDriver(id: "hrv", metric: .hrv, value: random.double(15...120), typical: random.double(15...120), effect: random.double(-30...30)),
                           ScoreDriver(id: "debt", value: nil, effect: random.double(-15...2)),
                           ScoreDriver(id: "rhythm", metric: .bedtime, value: random.double(-120...120), typical: random.double(-90...60), effect: random.double(-3...3))]
            facts += HeraFacts.score(ScoreResult(kind: kind, value: state.hasNumber ? value : nil, state: state, drivers: drivers, engine: "t"), day: day, driverLabel: labels)
        }
        for metric in MetricID.allCases where metric.info.group != .scores && random.chance(0.3) {
            let span = metric.info.gauge
            func value() -> Double { random.double(span) }
            let low = value(), width = random.double(0...max(1, metric.info.minimumSpan))
            facts.append(HeraFacts.metric(metric, value(), day: day, typical: random.chance(0.5) ? value() : nil,
                                          low: random.chance(0.5) ? low : nil, high: random.chance(0.5) ? low + width : nil))
            if random.chance(0.3) {
                var values: [DayKey: Double] = [:]
                for offset in 0..<14 { values[day - offset] = value() }
                if let week = HeraFacts.week(metric, values: values, until: day) { facts.append(week) }
            }
            if random.chance(0.5), let goal = HeraFacts.goal(metric, value(), day: day) { facts.append(goal) }
        }
        if random.chance(0.6) { facts.append(HeraFacts.strainTarget(low: random.double(5...50), high: random.double(50...100), day: day)) }
        func clock() -> ClockTime { ClockTime(minutes: Int(random.double(0...1_439))) }
        if random.chance(0.7) {
            facts += HeraFacts.tonight(bedtime: clock(), windDown: random.chance(0.7) ? clock() : nil, needMinutes: random.chance(0.7) ? random.double(400...620) : nil,
                                       isLimited: random.chance(0.3), day: day)
        }
        if random.chance(0.6) { facts.append(HeraFacts.caffeineCutoff(random.chance(0.8) ? clock() : nil, day: day)) }
        if random.chance(0.4), let mode = HeraFacts.mode(DayMode.allCases[Int(random.double(0...3.99))], day: day) { facts.append(mode) }
        if random.chance(0.3) {
            facts.append(HeraFacts.alert(HeraAlert(id: "bodySignals", title: LocalText("Signals above your normal", "Signale über deinem Üblichen"),
                                                   text: LocalText("Resting heart rate and breathing are above your normal for two nights. Take it easy today.",
                                                                   "Ruhepuls und Atmung liegen seit zwei Nächten über deinem Üblichen. Lass es heute ruhig angehen."),
                                                   day: day - 1, isImportant: random.chance(0.5))))
        }
        facts += HeraFacts.plan((0..<Int(random.double(0...4))).map {
            HeraPlanItem(id: "p\($0)", title: ["Evening stretch", "5 km run", "Zahnarzt", String(repeating: "Long ", count: 40)][$0], time: random.chance(0.6) ? clock() : nil,
                         minutes: random.chance(0.5) ? random.double(5...120) : nil, isDone: random.chance(0.3), isSession: random.chance(0.5))
        }, day: day)
        if random.chance(0.5) { facts.append(HeraFacts.journalOpen(Int(random.double(0...12)), day: day)) }
        if random.chance(0.4) { facts += HeraFacts.labs(total: Int(random.double(1...60)), outside: Int(random.double(0...9)), reportDay: day - 30) }
        if random.chance(0.4) { facts += HeraFacts.biologicalAge(random.chance(0.8) ? random.double(20...80) : nil, exactAge: random.double(20...80), day: day) }
        if random.chance(0.4) { facts += health(random.double(0...100), change: random.double(-9...9), day: day) }
        return BuddyContext(screen: BuddyScreen.hera[Int(random.double(0...12.99))], day: day, time: clock(), facts: facts, isGerman: random.chance(0.5),
                            persona: .hera(BuddyTone.allCases[Int(random.double(0...2.99))]), wake: random.chance(0.3) ? clock() : nil, bedtime: random.chance(0.3) ? clock() : nil)
    }

    /// The facts of the Health Score as its page gives them.
    static func health(_ value: Double, change: Double = 0, day: DayKey = day) -> [BuddyFact] {
        let plain = FactFormat.number(decimals: 0, unit: LocalText("", ""))
        func part(_ id: String, _ label: LocalText, _ value: Double) -> BuddyFact {
            BuddyFact(id: HeraFactID.healthPart + id, label: LocalText("Part of the Health Score: \(label.en)", "Teil des Health Scores: \(label.de)"), number: value, format: plain, day: day)
        }
        func pillar(_ id: String, _ metric: MetricID, _ value: Double) -> BuddyFact {
            BuddyFact(id: HeraFactID.healthPillar + id, label: LocalText("Health Score, \(metric.info.title.en)", "Health Score, \(metric.info.title.de)"), number: value, format: .metric(metric), day: day, metric: metric)
        }
        return [BuddyFact(id: HeraFactID.healthTotal, label: MetricID.healthScore.info.title, number: value, format: .metric(.healthScore), day: day, metric: .healthScore),
                HeraFacts.note(HeraFactID.healthWord, LocalText("Health Score, word", "Health Score, Wort"), LocalText("Stable", "Stabil"), day: day),
                BuddyFact(id: HeraFactID.healthChange, label: LocalText("Health Score, change in 28 days", "Health Score, Veränderung in 28 Tagen"), number: change,
                          format: .signed(decimals: 0, unit: LocalText("points", "Punkte")), day: day),
                pillar("body", .bodyScore, 71), pillar("mind", .mindScore, 68), pillar("soul", .soulScore, 60),
                part("body.sleep", LocalText("Sleep", "Schlaf"), 81), part("body.strength", LocalText("Strength", "Kraft"), 44),
                part("mind.stress", LocalText("Stress", "Stress"), 70), part("mind.daylight", LocalText("Daylight", "Tageslicht"), 55), part("soul.people", LocalText("People", "Menschen"), 62),
                HeraFacts.note(HeraFactID.healthStep + "1", LocalText("Idea 1", "Idee 1"), LocalText("Ten quiet minutes, three times. Breathing counts.", "Dreimal zehn ruhige Minuten. Atmen zählt."), day: day)]
    }

    static func fixture(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "sse", subdirectory: "Fixtures") else { throw CocoaError(.fileNoSuchFile) }
        return try Data(contentsOf: url)
    }

    static func turn(_ data: Data) throws -> ClaudeTurn {
        var parser = ClaudeStreamParser()
        _ = try parser.feed(data: data)
        return try parser.turn()
    }
}

/// Made-up models: one that takes everything, and one the list says nothing about.
extension ClaudeModel {
    static let a = ClaudeModel(id: "model-a", name: "Model A", efforts: [.low, .medium, .high], takesSchemas: true)
    static let b = ClaudeModel(id: "model-b", name: "Model B")
}
