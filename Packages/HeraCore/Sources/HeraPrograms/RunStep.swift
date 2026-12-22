import Foundation
import HeraBase

/// A step as it is really done: groups written out round by round, with the time the voice needs.
/// The runner, the audio guide and the length on the card all use this list, so they agree.
public struct RunStep: Codable, Hashable, Identifiable, Sendable {
    public var index: Int
    public var step: ProgramStep
    /// Round of a repeated group, 1 = first.
    public var round: Int?
    public var rounds: Int?
    /// Estimated length of the spoken text.
    public var speechSeconds: Double
    /// How long the step runs by itself, the voice included. nil = waits for a tap.
    public var seconds: Double?
    /// Speech before paced breathing begins.
    public var leadIn: Double

    public var id: Int { index }

    /// For the length on the card: a repetition takes about three seconds (two down and up plus a short stop),
    /// reading and doing an instruction about twenty.
    public var estimatedSeconds: Double {
        if let seconds { return seconds }
        return speechSeconds + (step.kind == .count ? Double(step.count ?? 10) * 3 : 20)
    }

    /// The key an answer is stored under: "rating" or "rating#2" in the second round.
    public var answerKey: String { (round ?? 1) > 1 ? "\(step.key)#\(round ?? 1)" : step.key }

    public static let introductionKey = "intro"
    /// Breathing without a length: one minute, long enough to notice, short enough for everyone.
    static let breathingDefault = 60.0

    public static func steps(of item: ProgramItem, style: VoiceStyle? = nil, language: SpeechLanguage = SpeechLanguage(code: "")) -> [RunStep] {
        let style = item.guide.style ?? style ?? .calm
        var result: [RunStep] = []

        func add(_ step: ProgramStep, round: Int? = nil, rounds: Int? = nil) {
            let speech = step.guide.say.isEmpty ? 0 : SpeechScript.seconds(step.guide.say, style: step.guide.style ?? style, language: language)
            var seconds: Double?, leadIn = 0.0
            switch step.kind {
            case .timer, .rest: seconds = max(step.seconds ?? 0, speech)
            case .audio: seconds = max(speech, step.seconds ?? 0)
            case .breathe:
                let breathing = step.seconds ?? step.count.flatMap { count in step.breath.map { $0.cycleSeconds * Double(count) } } ?? breathingDefault
                seconds = speech + breathing
                leadIn = speech
            case .instruction, .count, .measure, .question, .check: seconds = nil
            }
            // A timer without a time can't run; it waits for a tap instead.
            if seconds == 0 { seconds = nil }
            result.append(RunStep(index: result.count, step: step, round: round, rounds: rounds, speechSeconds: speech, seconds: seconds, leadIn: leadIn))
        }

        if item.steps.isEmpty {
            let kind: StepKind = item.guide.say.isEmpty ? (item.seconds == nil ? .instruction : .timer) : item.seconds == nil ? .audio : .timer
            add(ProgramStep(key: item.key, kind: item.metric != nil && item.seconds == nil && item.guide.say.isEmpty ? .measure : kind, title: item.title,
                            text: item.text, seconds: item.seconds, intensity: item.intensity, metric: item.metric, guide: item.guide))
            return result
        }
        if !item.guide.say.isEmpty {
            var guide = item.guide
            // The bells belong to the whole session, `AudioGuide` places them.
            guide.bell = nil
            add(ProgramStep(key: introductionKey, kind: .audio, title: item.title, text: item.text, guide: guide))
        }
        var index = 0
        while index < item.steps.count {
            let first = item.steps[index]
            guard !first.group.isEmpty else { add(first); index += 1; continue }
            var end = index
            while end < item.steps.count, item.steps[end].group == first.group { end += 1 }
            let group = item.steps[index..<end]
            let rounds = min(max(group.compactMap(\.rounds).first ?? 1, 1), HeraFileFormat.Limit.rounds)
            for round in 1...rounds {
                // After the last round the next step follows, not another pause.
                let isLast = round == rounds && rounds > 1
                for step in isLast && group.last?.kind == .rest ? group.dropLast() : group { add(step, round: round, rounds: rounds) }
            }
            index = end
        }
        return result
    }
}

extension ProgramItem {
    /// The same session with about `share` of the time left out: fewer rounds where steps repeat, shorter timers elsewhere.
    /// Four minutes of an interval stay four minutes, otherwise it would be a different training. That is why the share that is
    /// really left out comes along. nil when nothing can get shorter.
    func shortened(by share: Double) -> (item: ProgramItem, share: Double)? {
        let keep = 1 - Stats.clamp(share, 0, 0.95)
        func time(_ seconds: Double) -> Double {
            // Steps of five seconds, so timers stay readable; never below ten.
            seconds <= 10 ? seconds : max(10, (seconds * keep / 5).rounded() * 5)
        }
        var result = self
        for index in steps.indices {
            let step = steps[index]
            if !step.group.isEmpty, let rounds = steps.first(where: { $0.group == step.group && $0.rounds != nil })?.rounds, rounds > 1 {
                if step.rounds != nil { result.steps[index].rounds = max(1, Int((Double(rounds) * keep).rounded())) }
                continue
            }
            result.steps[index].seconds = step.seconds.map(time)
            if step.kind == .count || step.kind == .breathe { result.steps[index].count = step.count.map { max(1, Int((Double($0) * keep).rounded(.up))) } }
        }
        if steps.isEmpty { result.seconds = seconds.map(time) }
        func length(_ item: ProgramItem) -> Double { RunStep.steps(of: item).reduce(0) { $0 + $1.estimatedSeconds } }
        let before = length(self), real = before > 0 ? 1 - length(result) / before : 0
        guard real >= 0.005 else { return nil }
        // A length written for the whole session shrinks as much as its steps do.
        if !steps.isEmpty { result.seconds = seconds.map { max(10, ($0 * (1 - real) / 5).rounded() * 5) } }
        return (result, real)
    }
}
