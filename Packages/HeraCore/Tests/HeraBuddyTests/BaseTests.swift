import Foundation
import HeraBase
@testable import HeraBuddy
import Testing

@Suite struct FactTests {
    @Test func values() {
        let sleep = HeraFacts.metric(.timeAsleep, 452, day: Sample.day, typical: 415)
        #expect(sleep.valueText == "7h 32m" && sleep.comparisonText == "usually 6h 55m")
        let target = HeraFacts.strainTarget(low: 78, high: 46, day: Sample.day)
        #expect(target.valueText == "46–78%" && !target.isMissing && target.comparisonText == nil)
        #expect(HeraFacts.metric(.hrv, nil, day: Sample.day, typical: 50).valueText == "Nothing recorded")
        #expect(HeraFacts.metric(.hrv, .nan, day: Sample.day).isMissing)
        HeraLanguage.$forced.withValue(true) {
            #expect(target.valueText == "46–78\u{00A0}%")
            #expect(FactSheet.line(HeraFacts.metric(.hrv, 58.4, day: Sample.day, typical: 52.5, low: 44, high: 62)) == "hrv: HRV im Schlaf = 58\u{00A0}ms (sonst 52\u{00A0}ms, Bereich 44–62\u{00A0}ms)")
        }
        #expect(BuddyFact(id: "x", label: LocalText("a", "a"), number: 1_350, format: .clock).valueText == "22:30")
        #expect(BuddyFact(id: "x", label: LocalText("a", "a"), number: 2, format: .signed(decimals: 1, unit: LocalText("h", "h"))).valueText == "+2.0\u{00A0}h")
        #expect(BuddyFact(id: "x", label: LocalText("a", "a"), format: .waiting(have: 2, need: 4)).valueText == "2 of 4 so far")
    }

    @Test func scoreFacts() {
        let facts = HeraFacts.score(Sample.recovery(state: .calibrating(have: 9, need: 14)), day: Sample.day, driverLabel: Sample.labels)
        // The unnamed driver and the one without data stay out.
        #expect(facts.map(\.id) == ["recovery", "recovery.state", "recovery.driver.hrv", "recovery.driver.sleep"])
        #expect(facts[id: "recovery.driver.hrv"]?.effect == 8)
        #expect(facts[id: "recovery.state"]?.valueText == "still learning what is normal for you, day 9 of 14")
        let early = HeraFacts.score(ScoreResult(kind: .recovery, value: nil, state: .tooEarly(have: 2, need: 4), engine: "t"), day: Sample.day)
        #expect(early.count == 1 && early[0].isMissing)
        // A result that carries a number although its state says there is none.
        #expect(HeraFacts.score(ScoreResult(kind: .sleep, value: 50, state: .noData(.noSleep), engine: "t"), day: Sample.day)[0].number == nil)
    }

    @Test func week() {
        var values: [DayKey: Double] = [:]
        for offset in 0..<7 { values[Sample.day - offset] = 9_000; values[Sample.day - 7 - offset] = 8_000 }
        let fact = HeraFacts.week(.steps, values: values, until: Sample.day)
        #expect(fact?.number == 9_000 && fact?.typical == 8_000)
        #expect(HeraFacts.week(.steps, values: [:], until: Sample.day) == nil)
        for offset in 0..<4 { values[Sample.day - offset] = .nan }
        #expect(HeraFacts.week(.steps, values: values, until: Sample.day) == nil)
    }

    @Test func planOrder() {
        let facts = HeraFacts.plan([HeraPlanItem(id: "a", title: "A"), HeraPlanItem(id: "b", title: "B", time: Sample.clock("18:00"), minutes: 45, isSession: true),
                                    HeraPlanItem(id: "c", title: "C", time: Sample.clock("07:00"), isDone: true), HeraPlanItem(id: "d", title: "D", time: Sample.clock("09:00"), minutes: .nan)], day: Sample.day)
        #expect(facts.map(\.id) == ["plan.item.d", "plan.session.b", "plan.item.a", "plan.done.c"])
        #expect(facts.map(\.valueText) == ["09:00", "18:00, 45m", "planned", "07:00, done"])
    }

    @Test func sheetKeepsTheImportantOnes() {
        let facts = (0..<300).map { BuddyFact(id: "f\($0)", label: LocalText("Fact", "Fakt"), number: Double($0), format: .number(decimals: 0, unit: LocalText("", "")), importance: $0 == 250 ? .critical : .normal) }
        let kept = FactSheet.fitting(facts)
        #expect(kept.contains { $0.id == "f250" } && kept.count < 300 && FactSheet.text(facts).count <= FactSheet.characterLimit)
        #expect(kept.map(\.id) == facts.map(\.id).filter { id in kept.contains { $0.id == id } })
        #expect(FactSheet.line(BuddyFact(id: "x", label: LocalText("a\nFACTS", "a"), format: .words(LocalText("b\nc", "b")))) == "x: a FACTS = b c")
        #expect(FactSheet.fitting([]).isEmpty)
    }

    @Test func mentionedFacts() {
        let used = FactSheet.mentioned(in: "Your recovery is 74%, and lights out at 22:45.", facts: Sample.facts())
        #expect(used.map(\.id).contains("recovery") && used.map(\.id).contains("tonight.bedtime"))
        #expect(!used.map(\.id).contains("steps"))
    }

    /// A score and one of its parts can carry the same value, and short names hide in longer ones.
    @Test func mentionedOnce() {
        func fact(_ id: String, _ label: String, _ number: Double, _ metric: MetricID? = nil) -> BuddyFact {
            BuddyFact(id: id, label: LocalText(label, label), number: number, format: metric.map(FactFormat.metric) ?? .number(decimals: 0, unit: LocalText("", "")), metric: metric)
        }
        let facts = [fact("recovery", "Recovery", 68, .recovery), fact("recovery.driver.hrv", "HRV asleep", 59, .hrv), fact("sleepScore", "Sleep", 90, .sleepScore),
                     fact("recovery.driver.sleep", "Sleep", 90, .sleepScore), fact("stress.driver.sleep", "Asleep", 2), fact("hrv", "HRV asleep", 59, .hrv),
                     fact("oxygen", "Blood oxygen", 90, .oxygen), fact("steps", "Steps", 3, .steps)]
        #expect(FactSheet.mentioned(in: "Recovery is 68%, high. HRV asleep: 59\u{00A0}ms, +3 points. Sleep: 90%, +2 points.", facts: facts).map(\.id)
            == ["recovery", "recovery.driver.hrv", "sleepScore"])
        #expect(FactSheet.mentioned(in: "You were at 159\u{00A0}ms and slept oversleepy.", facts: facts).isEmpty)
        #expect(FactSheet.mentioned(in: "It was 59\u{00A0}ms.", facts: facts).map(\.id) == ["recovery.driver.hrv"])
    }

    @Test func contextLookup() {
        let context = Sample.context()
        #expect(context.known("nutrition") == nil && context.fact("nutrition") != nil && context.known("hrv")?.number == 58.4)
        #expect(context.on(.sleep, german: true).isGerman && context.on(.sleep).screen == .sleep)
        #expect(context.facts(["hrv", "nope"]).count == 1)
    }

    @Test func factsSurviveStorage() throws {
        let facts = Sample.facts()
        #expect(try JSONDecoder().decode([BuddyFact].self, from: JSONEncoder().encode(facts)) == facts)
    }
}

@Suite struct DayPartTests {
    @Test(arguments: [("06:59", DayPart.night), ("07:00", .morning), ("10:59", .morning), ("11:00", .midday), ("18:59", .midday), ("19:00", .evening), ("22:59", .evening), ("23:00", .night), ("02:00", .night)])
    func ordinaryDay(_ time: String, _ part: DayPart) {
        #expect(DayPart.at(Sample.clock(time)) == part)
    }

    @Test func nightWorkerAndOddDays() {
        let wake = Sample.clock("15:00"), bed = Sample.clock("07:00")
        #expect(DayPart.at(Sample.clock("15:30"), wake: wake, bedtime: bed) == .morning)
        #expect(DayPart.at(Sample.clock("01:00"), wake: wake, bedtime: bed) == .midday)
        #expect(DayPart.at(Sample.clock("05:00"), wake: wake, bedtime: bed) == .evening)
        #expect(DayPart.at(Sample.clock("10:00"), wake: wake, bedtime: bed) == .night)
        #expect(DayPart.at(Sample.clock("10:00"), wake: wake, bedtime: wake) == .night)
        #expect(DayPart.at(Sample.clock("12:00"), wake: Sample.clock("10:00"), bedtime: Sample.clock("14:00")) == .evening)
    }
}

@Suite struct OverlayPolicyTests {
    let policy = OverlayPolicy()
    func message(_ topic: BuddyTopic = .morning, id: String? = nil, _ urgency: BuddyUrgency = .normal) -> BuddyMessage {
        BuddyMessage(id: id ?? topic.rawValue, topic: topic, symbol: "x", title: "", lines: [], urgency: urgency)
    }
    func record(_ topic: String, _ time: String, day: DayKey = Sample.day, dismissed: Bool = false) -> OverlayRecord {
        OverlayRecord(messageID: topic, topic: BuddyTopic(rawValue: topic), day: day, time: Sample.clock(time), wasDismissed: dismissed)
    }
    func decide(_ message: BuddyMessage, _ history: [OverlayRecord] = [], at time: String = "12:00", _ situation: OverlaySituation = .init(), policy: OverlayPolicy? = nil) -> OverlayDecision {
        (policy ?? self.policy).decide(message, history: history, situation: situation, day: Sample.day, time: Sample.clock(time))
    }

    @Test func reasons() {
        #expect(decide(message()) == .show)
        #expect(decide(message(), policy: OverlayPolicy(isOn: false)) == .hold(.turnedOff))
        #expect(decide(message(.morning, .quiet)) == .hold(.notUrgentEnough))
        #expect(decide(message(), [record("morning", "08:00")]) == .hold(.alreadyShown))
        #expect(decide(message(id: "new"), [record("morning", "08:00")]) == .hold(.sameTopicToday))
        #expect(decide(message(id: "new"), [record("morning", "08:00", day: Sample.day - 1)]) == .show)
        #expect(decide(message(), [record("a", "11:00")]) == .hold(.tooSoon))
        #expect(decide(message(), [record("a", "10:30")]) == .show)
        #expect(decide(message(), [record("a", "12:30")]) == .hold(.tooSoon))
        #expect(decide(message(), [record("a", "07:00"), record("b", "08:40"), record("c", "10:20")]) == .hold(.enoughForToday))
        #expect(decide(message(), [record("a", "07:00", dismissed: true), record("b", "08:40", dismissed: true)]) == .hold(.keepsBeingDismissed))
        #expect(decide(message(), [record("a", "07:00", dismissed: true), record("b", "08:40")]) == .show)
    }

    @Test func neverOverAnInputSheetAndNeverAtNight() {
        for situation in [OverlaySituation(isInputOpen: true), .init(isChatOpen: true), .init(isOnboarding: true), .init(isWorkoutRunning: true)] {
            #expect(decide(message(.alert, .important), at: "12:00", situation) == .hold(.screenIsBusy))
        }
        for time in ["22:00", "23:59", "00:00", "05:59"] { #expect(decide(message(.alert, .important), at: time) == .hold(.quietHours)) }
        #expect(decide(message(.alert, .important), at: "06:00") == .show && decide(message(), at: "21:59") == .show)
        #expect(!OverlayPolicy(quietFrom: Sample.clock("10:00"), quietUntil: Sample.clock("10:00")).isQuiet(at: Sample.clock("10:00")))
        #expect(OverlayPolicy(quietFrom: Sample.clock("13:00"), quietUntil: Sample.clock("14:00")).isQuiet(at: Sample.clock("13:30")))
    }

    @Test func importantSkipsTheLimits() {
        let full = [record("a", "09:00", dismissed: true), record("b", "11:00", dismissed: true), record("c", "11:59", dismissed: true)]
        #expect(decide(message(.alert, .important), full) == .show)
        #expect(policy.next(from: [message(), message(.alert, .important)], history: [], day: Sample.day, time: Sample.clock("12:00"))?.topic == .alert)
        #expect(policy.next(from: [], history: [], day: Sample.day, time: Sample.clock("12:00")) == nil)
    }

    @Test func neverMoreThanTheLimitInAYear() {
        var random = Random(3), history: [OverlayRecord] = []
        for offset in 0..<365 {
            let day = Sample.day + offset
            for minute in stride(from: 0, to: 1_440, by: 20) {
                let message = message(BuddyTopic(rawValue: "t\(Int(random.double(0...9)))"), id: "\(offset).\(minute)")
                let time = ClockTime(minutes: minute)
                if policy.decide(message, history: history, day: day, time: time) == .show {
                    history = OverlayPolicy.pruned(history, today: day)
                    history.append(OverlayRecord(message, day: day, time: time))
                }
            }
            let today = history.filter { $0.day == day }
            #expect(today.count <= 3 && Set(today.map(\.topic)).count == today.count)
        }
        #expect(history.count <= OverlayPolicy.keepDays * 3)
    }
}

@Suite struct LadderTests {
    let ready = BrainAvailability(onDevice: .available, hasKey: true, isOnline: true, allowsCloud: true)
    func settings(cloud: Bool = false, consent: Bool = true, hides: Bool = false) -> BrainSettings {
        var settings = HeraCloud.standardSettings
        settings.cloudModelID = "model-a"
        settings.usesCloud = cloud
        settings.hidesHealthDataFromCloud = hides
        if consent { settings.consent = HeraCloud.consent(for: settings, on: Sample.day) }
        return settings
    }

    @Test func cloudIsOffByDefault() {
        #expect(!HeraCloud.standardSettings.usesCloud && !HeraCloud.standardSettings.hasConsent)
        #expect(BrainLadder.steps(for: .question(hasLocalAnswer: false), settings: HeraCloud.standardSettings, availability: ready) == [.onDevice, .templates])
    }

    @Test func order() {
        let ask = BuddyTask.question(hasLocalAnswer: false)
        #expect(BrainLadder.steps(for: ask, settings: settings(cloud: true), availability: ready) == [.cloud, .onDevice, .templates])
        #expect(BrainLadder.steps(for: .question(hasLocalAnswer: true), settings: settings(), availability: ready) == [.templates])
        #expect(BrainLadder.steps(for: .question(hasLocalAnswer: false, needsHistory: true), settings: settings(), availability: ready) == [.templates])
        #expect(BrainLadder.steps(for: .nameTests, settings: settings(cloud: true), availability: ready) == [.onDevice, .cloud])
        #expect(BrainLadder.steps(for: .nameTests, settings: settings(), availability: ready) == [.onDevice])
        #expect(BrainLadder.steps(for: .nameTests, settings: settings(cloud: true, consent: false), availability: ready) == [.onDevice])
        #expect(BrainLadder.steps(for: .reword, settings: settings(cloud: true), availability: ready) == [.onDevice, .templates])
        #expect(BrainLadder.steps(for: ask, settings: settings(cloud: true, consent: false), availability: ready) == [.onDevice, .templates])
    }

    @Test func alwaysEndsWithTemplatesAndNeverLeavesWithoutPermission() {
        for state in OnDeviceState.allCases {
            #expect(!state.explanation.isEmpty)
            for bits in 0..<64 {
                func on(_ bit: Int) -> Bool { bits & (1 << bit) != 0 }
                let availability = BrainAvailability(onDevice: state, hasKey: on(0), isOnline: on(1), allowsCloud: on(2))
                let settings = settings(cloud: on(3), consent: on(4))
                for task in [BuddyTask.reword, .question(hasLocalAnswer: on(5))] {
                    let steps = BrainLadder.steps(for: task, settings: settings, availability: availability)
                    #expect(steps.last == .templates && Set(steps).count == steps.count)
                    if steps.contains(.cloud) { #expect(on(0) && on(1) && on(2) && on(3) && on(4) && task != .reword) }
                    if steps.contains(.onDevice) { #expect(state == .available) }
                }
            }
        }
    }

    @Test func consentCoversOnlyWhatWasAsked() {
        var changed = settings(cloud: true)
        #expect(changed.hasConsent)
        changed.cloudModelID = "model-b"
        #expect(!changed.hasConsent)
        var hidden = settings(cloud: true, hides: true)
        #expect(hidden.hasConsent)
        hidden.hidesHealthDataFromCloud = false
        #expect(!hidden.hasConsent)
        var narrower = settings(cloud: true)
        narrower.hidesHealthDataFromCloud = true
        #expect(narrower.hasConsent)
        narrower.turnCloudOff()
        #expect(!narrower.usesCloud && narrower.consent == nil)
        #expect(!CloudConsent(version: 0, day: Sample.day, provider: "a", modelID: "b", includesHealthData: true).covers(provider: "a", modelID: "b", includesHealthData: false))
    }

    // Spec 08, 11.6, example 21.
    @Test func budget() {
        let budget = ContextBudget()
        #expect(!budget.mustRestart(usedTokens: 3_376) && budget.mustRestart(usedTokens: 3_377))
        #expect(estimatedTokens("") == 0 && estimatedTokens("abc") == 1 && estimatedTokens("abcd") == 2)
    }

    @Test func faces() {
        func message(_ feeling: BuddyFeeling) -> BuddyMessage {
            BuddyMessage(id: "a", topic: .answer, symbol: "", title: "", lines: [BuddyLine(symbol: "", text: "", why: ["a"], feeling: feeling), BuddyLine(symbol: "", text: "", why: [])])
        }
        #expect(BuddyMood.current() == .idle && BuddyMood.current(isResting: true) == .resting)
        #expect(BuddyMood.current(isWorking: true, isSpeaking: true, message: message(.praise)) == .thinking)
        #expect(BuddyMood.current(isSpeaking: true, message: message(.neutral)) == .explaining)
        #expect(BuddyMood.current(message: message(.missing)) == .uncertain)
        // A serious topic keeps her calm, also while she talks and at night.
        #expect(BuddyMood.current(isSpeaking: true, message: message(.concern)) == .supportive)
        #expect(BuddyMood.current(message: message(.concern), isResting: true) == .supportive)
        // A good value is no reason to celebrate: that pose never comes from a message.
        #expect(BuddyMood.current(message: message(.praise)) == .encouraging)
        #expect(BuddyMood.celebrating.afterwards == .idle && BuddyMood.explaining.afterwards == .explaining)
    }

    @Test func presence() {
        #expect(BuddyPresence.allCases.map(\.showsFigure) == [true, true, false])
        #expect(BuddyPresence.allCases.map(\.speaksUnasked) == [true, true, false])
        #expect(Set(BuddyPresence.allCases.map(\.explanation)).count == 3)
    }
}

@Suite struct ChatTests {
    func message(_ role: ChatMessage.Role, _ text: String, _ brain: BrainKind? = nil) -> ChatMessage {
        ChatMessage(role: role, text: text, date: Date(timeIntervalSince1970: 0), brain: brain)
    }

    @Test func exchanges() {
        let chat = BuddyChat(messages: [message(.buddy, "Hi"), message(.person, "A"), message(.person, "B"), message(.notice, "Offline"), message(.buddy, "b"), message(.person, "C")])
        #expect(chat.exchanges == [.init(question: "B", answer: "b", askedAt: Date(timeIntervalSince1970: 0))])
        #expect(BuddyChat().recentExchanges(maxTokens: 100).isEmpty)
    }

    @Test func trimmingKeepsWholeExchanges() {
        var chat = BuddyChat()
        for index in 0..<10 { chat.add(message(.person, "Question \(index)")); chat.add(message(.buddy, "Answer \(index)", .cloud)) }
        let recent = chat.recentExchanges(maxTokens: 21)
        #expect(recent.map(\.question) == ["Question 7", "Question 8", "Question 9"])
        #expect(chat.recentExchanges(maxTokens: 10_000).count == 4)
        #expect(chat.recentExchanges(maxTokens: 1).isEmpty)
    }

    @Test func onlyCloudExchangesGoOut() {
        let chat = BuddyChat(messages: [message(.person, "A"), message(.buddy, "a", .cloud), message(.person, "B"), message(.buddy, "b", .onDevice), message(.person, "C"), message(.buddy, "c", .templates)])
        #expect(chat.recentExchanges(maxTokens: 10_000) == [.init(question: "A", answer: "a", brain: .cloud, askedAt: Date(timeIntervalSince1970: 0))])
    }

    @Test func cloudAnswersCanBeDeleted() {
        var chat = BuddyChat(messages: [message(.person, "A"), message(.buddy, "a", .templates), message(.person, "B"), message(.buddy, "b", .cloud)])
        chat.removeCloudAnswers()
        #expect(chat.messages.map(\.text) == ["A", "a"])
    }
}
