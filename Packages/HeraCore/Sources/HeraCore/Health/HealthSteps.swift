import Foundation
import HeraBase
import HeraPrograms
import HeraSleep

public struct HealthStepContext: Sendable {
    public var goals: [GoalPlan]
    public var runningPrograms: Set<String>
    public var interests: Set<StandingPartID>
    public var choices: HealthChoices
    public var isPausing: Bool
    public var isPregnant: Bool
    public var isUrgent: Bool
    public var needsKindWords: Bool

    public init(goals: [GoalPlan] = [], runningPrograms: Set<String> = [], interests: Set<StandingPartID> = [], choices: HealthChoices = HealthChoices(),
                isPausing: Bool = false, isPregnant: Bool = false, isUrgent: Bool = false, needsKindWords: Bool = false) {
        self.goals = goals
        self.runningPrograms = runningPrograms
        self.interests = interests
        self.choices = choices
        self.isPausing = isPausing
        self.isPregnant = isPregnant
        self.isUrgent = isUrgent
        self.needsKindWords = needsKindWords
    }
}

/// What to do next. Every suggestion changes one number of the last six weeks and asks the same formulas again, so its gain is the one the
/// score would really show. The person's goals and how easy it is decide the order.
public enum HealthSteps {
    /// 0…3 suggestions: the best one, then the best of the other pillars. Without a total there are none: then something is missing, not wrong.
    public static func next(_ standing: HealthStanding, inputs: HealthInputs, context: HealthStepContext) -> [HealthStep] {
        // A very high blood pressure needs a doctor, and nothing else next to it.
        guard standing.value != nil, !context.isUrgent else { return [] }
        let day = standing.day, lanes = HealthLanes(inputs, from: day, to: day), window = lanes.window(on: day)
        let possible = possible(standing, window, lanes, inputs, context)
        let goals = context.goals.filter { goal in
            GoalHelp.current(goal.metric, inputs.series[goal.metric] ?? MetricSeries(), today: day).map { !goal.goal.isMet(by: $0) } ?? true
        }
        let candidates = possible.compactMap { id in
            gain(id, standing, window, lanes, leftOut: inputs.leftOut).map { Candidate(id: id, gain: $0, goal: goals.first { goal in
                id.fits(goal, now: GoalHelp.current(goal.metric, inputs.series[goal.metric] ?? MetricSeries(), today: day))
            }) }
        }
        return rank(candidates, shown: Set(context.choices.shown), interests: context.interests).map { candidate in
            let id = candidate.id, tip = tip(for: id, inputs.states, on: day)
            var text = tip?.text ?? id.text(weakest: weakestFood(inputs.states[.nutrition], on: day))
            if tip == nil, id.isTraining, (window.age ?? 0) >= 65 || (window.cardio?.value ?? 0) == 0 {
                text = LocalText("Start easy. " + text.en, "Fang leicht an. " + text.de, alone: text.alone)
            }
            return HealthStep(id: id, part: id.part, title: id.title, text: text, gain: candidate.gain,
                              goal: candidate.goal.map { LocalText($0.title.isEmpty ? $0.metric.info.title.en : $0.title, $0.title.isEmpty ? $0.metric.info.title.de : $0.title) },
                              action: action(id, tip: tip, window, running: context.runningPrograms))
        }
    }

    // MARK: Which ones are possible

    private static func possible(_ standing: HealthStanding, _ window: HealthWindow, _ lanes: HealthLanes, _ inputs: HealthInputs,
                                 _ context: HealthStepContext) -> [HealthStepID] {
        let day = standing.day, weight = inputs.series[.weight]
        let now = weight?.latest(on: day, within: 30)?.value, before = weight.flatMap { $0.readings(until: day - 60, within: 60).last?.value }
        // Too light or quickly getting lighter: nothing that costs energy, and never a word about food.
        let isLosing = (window.bmi?.value ?? 25) < 18.5 || (now.flatMap { now in before.map { now <= 0.95 * $0 } } ?? false)
        let mind = standing[.mind], isLow = (mind?.value ?? 100) < 30 && (mind?.coverage ?? 0) >= 0.6
        return HealthStepID.allCases.filter { id in
            if let until = context.choices.notNow[id.rawValue], until > day { return false }
            if let program = id.program, context.runningPrograms.contains(program), id != .steps { return false }
            if context.isPausing, id.isTraining || id == .steps { return false }
            if context.isPregnant, [.intensity, .strength, .lessAlcohol].contains(id) { return false }
            if isLosing, [.food, .steps, .cardio, .intensity].contains(id) { return false }
            if context.needsKindWords || isLow, id.part.pillar != .body { return false }
            return isOpen(id, window, lanes, on: day)
        }
    }

    /// Whether there is anything left to do.
    private static func isOpen(_ id: HealthStepID, _ window: HealthWindow, _ lanes: HealthLanes, on day: DayKey) -> Bool {
        func answered(_ lane: [Double]) -> Int { lanes.values(lane, nights: false, on: day).count }
        switch id {
        case .sleep: return lanes.values(lanes.sleep, nights: true, on: day).count >= 14 && (better(id, lanes, on: day) ?? 0) - (window.sleep?.value ?? 0) >= 3
        case .steps: return window.steps.map { HealthEngine.steps($0.value, age: window.age) < 100 } ?? false
        case .cardio: return window.cardio.map { $0.value < 300 } ?? false
        case .intensity:
            return (window.cardio?.value ?? 0) >= 150 && (window.hard ?? 20) < 20 && (window.age ?? 65) < 65 && (window.recovery?.value ?? 0) >= 45
        case .strength: return window.strength.map { $0.value < 60 } ?? false
        case .food: return answered(lanes.nutrition) >= 14
        case .lessAlcohol: return (window.alcohol ?? window.alcoholAnswer).map { $0.value > 81 } ?? false
        case .smokeFree: return window.smoking?.smokesNow == true && window.smokingCoverage > 0
        case .stressDown: return window.stress.map { $0.value > 22 } ?? false
        case .daylight: return window.daylight.map { $0.value < 60 } ?? false
        case .people: return answered(lanes.people) >= 7 && (window.people?.value ?? 3) < 3
        case .quiet: return (window.quiet?.value ?? 0) < 70
        case .gratitude: return (window.gratitude?.value ?? 0) < 3
        case .nature: return answered(lanes.nature) >= 7 && (window.nature?.value ?? 3) < 3
        }
    }

    // MARK: Gain

    /// The better quarter of the person's own days: they show what is possible.
    private static func better(_ id: HealthStepID, _ lanes: HealthLanes, on day: DayKey) -> Double? {
        Stats.percentile(id == .sleep ? lanes.values(lanes.sleep, nights: true, on: day) : lanes.values(lanes.nutrition, nights: false, on: day), 0.75)
    }

    private static func gain(_ id: HealthStepID, _ standing: HealthStanding, _ window: HealthWindow, _ lanes: HealthLanes, leftOut: Set<String>) -> Double? {
        gain(id, standing, window, better: better(id, lanes, on: standing.day), leftOut: leftOut)
    }

    /// Points of the total after four weeks. Counted with Hera's own parts, also when another app owns one: Hera can't calculate her formula,
    /// but the size is right.
    static func gain(_ id: HealthStepID, _ standing: HealthStanding, _ window: HealthWindow, better: Double?, leftOut: Set<String> = []) -> Double? {
        // After 28 days this much of the six weeks is new.
        let new = 0.857, own = HealthEngine.ownParts(window)
        guard let index = own.firstIndex(where: { $0.id == id.part }) else { return nil }
        let share = standing[id.part]?.share ?? 0
        guard let value = own[index].value else { return share > 0 ? 5 * share : nil }
        guard let goal = HealthEngine.ownParts(changed(window, by: id, better: better)).first(where: { $0.id == id.part })?.value else { return nil }
        let difference = new * (goal - value)
        guard let total = HealthEngine.combine(own, leftOut: leftOut).value else { return share * difference }
        var after = own
        after[index].value = value + difference
        return HealthEngine.combine(after, leftOut: leftOut).value.map { $0 - total }
    }

    /// The same six weeks with one habit changed.
    static func changed(_ window: HealthWindow, by id: HealthStepID, better: Double? = nil) -> HealthWindow {
        var result = window
        func more(_ known: Known?, _ amount: Double, upTo limit: Double = .infinity) -> Known? { known?.with { max($0, min($0 + amount, limit)) } }
        switch id {
        case .sleep: result.sleep = window.sleep?.with { max($0, better ?? $0) }
        case .steps: result.steps = more(window.steps, 2_000, upTo: 10_000)
        case .cardio: result.cardio = more(window.cardio, 60)
        case .intensity: result.cardio = more(window.cardio, 30)
        case .strength: result.strength = window.strength?.with { $0 < 20 ? 40 : $0 + 20 }
        case .food: result.nutrition = window.nutrition?.with { max($0, better ?? $0) }
        case .lessAlcohol:
            result.alcohol = window.alcohol?.with { 0.7 * $0 }
            result.alcoholAnswer = window.alcoholAnswer?.with { 0.7 * $0 }
        case .smokeFree: result.smoking?.yearsSinceQuitting = 0
        case .stressDown: result.stress = window.stress?.with { max(0, $0 - 5) }
        case .daylight: result.daylight = more(window.daylight, 20)
        case .people: result.people = more(window.people, 1, upTo: 7)
        // Something new begins to count as soon as it is done.
        case .quiet: result.quiet = more(window.quiet, 30) ?? Known(30)
        case .gratitude: result.gratitude = window.gratitude?.with { max($0, 3) } ?? Known(3)
        case .nature: result.nature = more(window.nature, 1, upTo: 7)
        }
        return result
    }

    // MARK: Order

    struct Candidate {
        var id: HealthStepID
        var gain: Double
        /// A goal of the person it fits to.
        var goal: GoalPlan?
    }

    static func rank(_ candidates: [Candidate], shown: Set<String> = [], interests: Set<StandingPartID> = []) -> [Candidate] {
        func fit(_ candidate: Candidate) -> Double { candidate.goal != nil ? 2 : interests.contains(candidate.id.part) ? 1.4 : 1 }
        // Smoke-free starts small in the score and is the biggest step of all, so it doesn't need the half point.
        // What fits a goal counts from 0.15 on, which is written as 0.2.
        var open = candidates.filter { $0.gain >= (fit($0) > 1 || $0.id == .smokeFree ? 0.15 : 0.5) }, chosen: [Candidate] = []
        while chosen.count < 3 {
            // What stood there yesterday keeps a small lead.
            func rank(_ candidate: Candidate) -> Double {
                candidate.gain * candidate.id.ease * fit(candidate) * (shown.contains(candidate.id.rawValue) ? 1.2 : 1)
            }
            // Something from another pillar always comes first, also when it brings less. Else all three can be about the same one.
            let named = Set(chosen.map(\.id.part.pillar)), others = open.filter { !named.contains($0.id.part.pillar) }, pool = others.isEmpty ? open : others
            guard let best = pool.map(rank).max(), let next = pool.first(where: { rank($0) == best }) else { break }
            chosen.append(next)
            open.removeAll { $0.id.part == next.id.part }
        }
        return chosen
    }

    // MARK: What it says and does

    /// The newest tip of the app that knows more about it, for two weeks.
    private static func tip(for id: HealthStepID, _ states: [SisterScoreKind: [DayKey: SisterScore]], on day: DayKey) -> SisterTip? {
        let kind: SisterScoreKind? = switch id { case .food: .nutrition; case .stressDown: .mind; case .quiet: .soul; default: nil }
        guard let kind, let newest = states[kind]?.values.filter({ $0.day <= day }).max(by: { $0.day < $1.day }), day - newest.day <= 14 else { return nil }
        return newest.tip
    }

    /// From the finished days of two weeks: at breakfast every day lacks something, and one day alone decides nothing.
    private static func weakestFood(_ days: [DayKey: SisterScore]?, on day: DayKey) -> LocalText? {
        let known = (days ?? [:]).values.filter { !$0.isRunning && $0.day <= day && day - $0.day <= 14 }.sorted { $0.day > $1.day }
        let parts = Dictionary(grouping: known.flatMap(\.parts), by: \.id).values.compactMap { part -> (title: LocalText, id: String, room: Double)? in
            guard let value = Stats.mean(part.map(\.value)), value < 70, let weight = Stats.mean(part.map(\.weight)) else { return nil }
            return (part[0].title, part[0].id, weight * (100 - value))
        }
        return parts.max { ($0.room, $1.id) < ($1.room, $0.id) }?.title
    }

    private static func action(_ id: HealthStepID, tip: SisterTip?, _ window: HealthWindow, running: Set<String>) -> HealthAction {
        if let url = tip?.url, let app = SiblingApp(rawValue: url.scheme?.lowercased() ?? "") { return .sister(app, url) }
        if let program = id.program, !running.contains(program) { return .program(program) }
        switch id {
        case .steps: return .goal(.steps, (((window.steps?.value ?? 6_000) + 2_000) / 500).rounded() * 500)
        case .food: return .metric(.nutrition)
        case .lessAlcohol: return .question("alcohol")
        case .gratitude: return .question("gratitude")
        case .people: return .reminder(LocalText("Meet someone this week", "Diese Woche jemanden treffen"))
        case .nature: return .reminder(LocalText("Half an hour in the green", "Eine halbe Stunde ins Grüne"))
        case .smokeFree: return .metric(.biologicalAge)
        case .quiet, .sleep, .cardio, .intensity, .strength, .stressDown, .daylight: return .session
        }
    }
}

extension HealthStepID {
    public var part: StandingPartID {
        switch self {
        case .sleep: .sleep
        case .steps: .movement
        case .cardio, .intensity, .strength: .fitness
        case .food: .nutrition
        case .lessAlcohol, .smokeFree: .substances
        case .stressDown: .stress
        case .daylight: .daylight
        case .people: .connection
        case .quiet, .gratitude: .calm
        case .nature: .nature
        }
    }

    /// Key of the program that helps, see `BuiltInProgram`.
    var program: String? {
        switch self {
        case .sleep: "better-sleep"
        case .steps: "move-more"
        case .cardio: "zone-2-base"
        case .intensity: "norwegian-4x4"
        case .strength: "strength-basics"
        case .stressDown: "stress-down"
        case .daylight: "morning-light"
        case .food, .lessAlcohol, .smokeFree, .people, .quiet, .gratitude, .nature: nil
        }
    }

    /// How easy it is to begin, 0…1.
    var ease: Double {
        switch self {
        case .steps, .daylight, .quiet, .gratitude: 1
        case .sleep, .food, .stressDown, .people, .nature: 0.9
        case .cardio, .strength, .lessAlcohol: 0.8
        case .intensity: 0.7
        case .smokeFree: 0.6
        }
    }

    var isTraining: Bool { [.cardio, .intensity, .strength].contains(self) }

    /// Whether this helps on the way to the goal. Who wants to weigh more needs strength and not more steps.
    func fits(_ plan: GoalPlan, now: Double?) -> Bool {
        let isUp = switch plan.goal.comparison {
        case .atLeast, .above: true
        case .atMost, .below: false
        case .equal, .between: now.map { $0 < plan.goal.value } ?? false
        }
        return switch plan.metric {
        case .weight, .bodyMassIndex: self == (isUp ? .strength : .steps)
        case .bodyFat, .waist: !isUp && self == .steps
        default: fits(plan.metric)
        }
    }

    /// Whether a goal with this metric is about the same thing. A goal for the weight means moving, and never eating less.
    func fits(_ metric: MetricID) -> Bool {
        switch metric {
        case .alcohol: self == .lessAlcohol
        case .stress, .daytimeStress, .sleepStress, .hrv, .mood: self == .stressDown
        case .recovery, .energy, .sleepingHeartRate: self == .sleep || self == .stressDown
        case .systolic, .diastolic: [.steps, .cardio, .lessAlcohol].contains(self)
        case .biologicalAge: part.pillar == .body
        case .daylight: self == .daylight
        case .mindfulMinutes: self == .quiet || self == .gratitude
        case .weight, .bodyFat, .waist, .bodyMassIndex, .steps, .exerciseMinutes, .activeEnergy, .standHours, .flights, .distanceWalkRun: self == .steps
        case .strengthMinutes, .hardSets, .liftedVolume, .leanMass, .gripStrength: self == .strength
        case .vo2Max, .cardioMinutes, .zones23Minutes, .zones45Minutes, .restingHeartRate, .heartRateRecovery, .walkingHeartRate: self == .cardio || self == .intensity
        default: metric.info.group == .sleep || metric == .sleepScore ? self == .sleep : metric.info.group == .food || metric == .nutrition ? self == .food : false
        }
    }

    var title: LocalText {
        switch self {
        case .sleep: LocalText("More nights like your good ones", "Mehr Nächte wie deine guten")
        case .steps: LocalText("2,000 more steps", "2.000 Schritte mehr")
        case .cardio: LocalText("One easy hour a week", "Eine lockere Stunde pro Woche")
        case .intensity: LocalText("A few hard minutes", "Ein paar harte Minuten")
        case .strength: LocalText("Strength twice a week", "Zweimal Kraft pro Woche")
        case .food: LocalText("More days of eating well", "Mehr Tage mit gutem Essen")
        case .lessAlcohol: LocalText("One evening less with alcohol", "Ein Abend weniger mit Alkohol")
        case .smokeFree: LocalText("Smoke-free, one day at a time", "Rauchfrei, Tag für Tag")
        case .stressDown: LocalText("Breaks that calm you", "Pausen, die beruhigen")
        case .daylight: LocalText("20 minutes more daylight", "20 Minuten mehr Tageslicht")
        case .people: LocalText("One more meeting a week", "Ein Treffen mehr pro Woche")
        case .quiet: LocalText("Ten quiet minutes, three times", "Dreimal zehn ruhige Minuten")
        case .gratitude: LocalText("Three good things, three evenings", "Drei gute Dinge, drei Abende")
        case .nature: LocalText("Once more into the green", "Einmal mehr ins Grüne")
        }
    }

    /// - Parameter weakest: the part of the food with the most room, when somebody knows it.
    func text(weakest: LocalText?) -> LocalText {
        switch self {
        case .sleep: LocalText("Your better nights are already there. Two weeks of small changes help.",
                               "Deine besseren Nächte gibt es schon. Zwei Wochen mit kleinen Schritten helfen.")
        case .steps: LocalText("About 20 minutes of walking, split up as you like.", "Etwa 20 Minuten Gehen, aufgeteilt wie du magst.")
        case .cardio: LocalText("Slow enough to talk while you do it.", "So langsam, dass du dabei reden kannst.")
        case .intensity: LocalText("Once a week, short and with long breaks.", "Einmal pro Woche, kurz und mit langen Pausen.")
        case .strength: LocalText("Twenty minutes are enough to start.", "Zwanzig Minuten reichen für den Anfang.")
        case .food: weakest.map { LocalText("\($0.en) has the most room.", "Bei „\($0.de)“ ist am meisten Luft nach oben.") }
            ?? LocalText("The Nutrition page shows which part has the most room.",
                         "Auf der Seite „Ernährung“ siehst du, bei welchem Teil am meisten Luft nach oben ist.")
        case .lessAlcohol: LocalText("Your sleep notices first.", "Dein Schlaf merkt es zuerst.")
        case .smokeFree: LocalText("Your doctor or a quit line can make it easier.", "Deine Ärztin, dein Arzt oder das Rauchfrei-Telefon machen es leichter.")
        case .stressDown: LocalText("A few minutes, twice a day.", "Ein paar Minuten, zweimal am Tag.")
        case .daylight: LocalText("Best in the morning. Clouds are fine.", "Am besten morgens. Wolken machen nichts.")
        case .people: LocalText("A walk, a coffee or a long call.", "Ein Spaziergang, ein Kaffee oder ein langer Anruf.")
        case .quiet: LocalText("Spread over the week: breathing, sitting or whatever is quiet for you.",
                                "Auf die Woche verteilt: atmen, sitzen oder was für dich Ruhe ist.")
        case .gratitude: LocalText("I'll ask you in the journal.", "Ich frage dich im Journal danach.")
        case .nature: LocalText("Half an hour in a park counts.", "Eine halbe Stunde im Park zählt.")
        }
    }
}
