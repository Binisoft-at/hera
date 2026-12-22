import Foundation

/// Words and small decisions for the page that runs a session.
public extension RunStep {
    var headline: String { step.title.isEmpty ? step.kind.title : step.title }

    /// "4 min", "12 ×", "5 breaths": what the next step asks for, in one glance. nil when there is nothing to count.
    var amountText: String? {
        switch step.kind {
        case .count: return step.count.map { "\($0) ×" }
        case .breathe:
            guard let seconds, let breath = step.breath else { return seconds.map { Self.time($0) } }
            if step.seconds == nil, let count = step.count { return count == 1 ? tr("1 breath", "1 Atemzug") : tr("\(count) breaths", "\(count) Atemzüge") }
            return Self.time(seconds - leadIn) + " · " + breath.title
        case .timer, .rest, .audio: return seconds.map { Self.time($0) }
        case .measure: return step.metric?.title
        case .instruction, .question, .check: return nil
        }
    }

    /// Whole minutes stay whole, short times keep their seconds.
    private static func time(_ seconds: Double) -> String { PlanDuration.text(seconds >= 600 ? (seconds / 60).rounded() * 60 : seconds.rounded()) }

    var symbol: String {
        switch step.kind {
        case .instruction: "text.alignleft"
        case .timer: "timer"
        case .count: "repeat"
        case .breathe: "wind"
        case .measure: step.metric?.symbol ?? "ruler"
        case .question: "questionmark.bubble"
        case .check: "checkmark.circle"
        case .rest: "pause.circle"
        case .audio: "headphones"
        }
    }

    /// The person has to do something before it goes on.
    var waitsForTap: Bool { seconds == nil }
}

public extension ProgramItem {
    /// "Set 2 of 4" in strength training, "Round 2 of 4" everywhere else.
    func roundText(_ step: RunStep) -> String? {
        guard let round = step.round, let rounds = step.rounds, rounds > 1 else { return nil }
        return isStrength ? tr("Set \(round) of \(rounds)", "Satz \(round) von \(rounds)") : tr("Round \(round) of \(rounds)", "Runde \(round) von \(rounds)")
    }

    private var isStrength: Bool {
        guard case .activity(let kind)? = activity else { return false }
        return [.strength, .functionalStrength, .core].contains(kind)
    }

    var isWorkout: Bool { activity?.isWorkout ?? false }

    /// Counts as mindful minutes in Apple Health: breathing, meditation and guided rest, never a workout.
    var isMindful: Bool {
        switch activity {
        case .breathing?, .meditation?, .audio?: true
        case .activity(let kind)?: kind == .mindAndBody
        case .routine?, nil: steps.contains { $0.kind == .breathe }
        case .sauna?, .cold?, .reading?, .measurement?: false
        }
    }

    /// Ticks for the last three seconds help when the phone is in a pocket. A meditation must never tick.
    func ticksBeforeEnd(of step: RunStep) -> Bool {
        guard isWorkout, let seconds = step.seconds else { return false }
        return (step.step.kind == .timer || step.step.kind == .rest) && seconds >= 10
    }
}

/// Text and numbers that go with a running session.
public enum SessionDisplay {
    /// "About 12 min left".
    public static func timeLeft(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 45 else { return tr("Almost done", "Gleich geschafft") }
        let time = PlanDuration.text(max(1, (seconds / 60).rounded()) * 60)
        return tr("About \(time) left", "Noch etwa \(time)")
    }

    /// How full each little bar at the top is, 0…1. Many steps share one bar, so it stays readable.
    public static func bars(_ run: SessionRun, at now: Date, limit: Int = 16) -> [Double] {
        let count = run.steps.count
        guard count > 0 else { return [] }
        func share(_ index: Int) -> Double {
            if run.phase == .finished || index < run.index { return 1 }
            return index == run.index ? run.stepProgress(now) ?? 0 : 0
        }
        guard count > limit else { return (0..<count).map(share) }
        return (0..<limit).map { bar in
            let first = bar * count / limit, last = max(first + 1, (bar + 1) * count / limit)
            return (first..<last).reduce(0) { $0 + share($1) } / Double(last - first)
        }
    }

    /// A typed number: "81,5", "81.5" or " 1 200 ". Clock times ("23:15") and lengths ("7:30") for the metrics that need them.
    public static func value(_ text: String, for metric: MetricID) -> Double? {
        let plain = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
        guard !plain.isEmpty, plain.count <= 12 else { return nil }
        switch metric.info.format {
        case .clock: return ClockTime(plain).map { Double($0.aroundMidnight) }
        case .duration:
            if plain.contains(":") {
                let parts = plain.split(separator: ":").compactMap { Double($0) }
                return parts.count == 2 && parts.allSatisfy { $0 >= 0 } ? parts[0] * 60 + parts[1] : nil
            }
        case .number, .signed: break
        }
        guard let number = Double(plain.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "−", with: "-")), number.isFinite else { return nil }
        if case .signed = metric.info.format { return number }
        return number >= 0 && number < 1_000_000 ? number / metric.shownFactor : nil
    }

    /// The same number in the form a person types it, to begin with last time's value.
    public static func typed(_ value: Double, for metric: MetricID) -> String {
        switch metric.info.format {
        case .clock: return metric.text(value)
        case .duration: return "\(Int(value.rounded()))"
        case .number, .signed:
            let text = String(format: "%.\(metric.shownDecimals)f", value * metric.shownFactor)
            return HeraLanguage.isGerman ? text.replacingOccurrences(of: ".", with: ",") : text
        }
    }

    /// The step of the plus and minus buttons.
    public static func change(for metric: MetricID) -> Double {
        switch metric.info.format {
        case .number, .signed: metric.shownDecimals > 0 ? 0.1 / metric.shownFactor : metric.info.minimumSpan >= 500 ? 50 : 1
        case .duration: 1
        case .clock: 5
        }
    }

    /// The unit next to the field. Lengths are typed in minutes.
    public static func unit(for metric: MetricID) -> String {
        if case .duration = metric.info.format { return "min" }
        return metric.shownUnit
    }
}

/// What the last page of a session shows.
public struct SessionSummary: Equatable, Sendable {
    public struct Row: Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var value: String
        public var symbol: String
    }

    /// Time, steps, repetitions and breaths; the big numbers.
    public var facts: [Row] = []
    /// What was measured and answered.
    public var answers: [Row] = []

    public init(_ run: SessionRun) {
        facts.append(Row(id: "time", title: tr("Time", "Zeit"), value: PlanDuration.text(run.activeSeconds >= 60 ? (run.activeSeconds / 60).rounded() * 60 : run.activeSeconds), symbol: "clock"))
        if run.steps.count > 1 {
            facts.append(Row(id: "steps", title: tr("Steps", "Schritte"), value: tr("\(run.completed.count) of \(run.steps.count)", "\(run.completed.count) von \(run.steps.count)"), symbol: "list.bullet"))
        }
        let repetitions = run.counts.values.reduce(0, +)
        if repetitions > 0 {
            facts.append(Row(id: "reps", title: tr("Repetitions", "Wiederholungen"), value: HeraFormat.number(Double(repetitions)), symbol: "repeat"))
        }
        let breaths = run.steps.filter { run.completed.contains($0.index) }.reduce(0) { total, step in
            guard step.step.kind == .breathe, let pattern = step.step.breath, let seconds = step.seconds else { return total }
            return total + Int(((seconds - step.leadIn) / pattern.cycleSeconds).rounded())
        }
        if breaths > 0 { facts.append(Row(id: "breaths", title: tr("Breaths", "Atemzüge"), value: "\(breaths)", symbol: "wind")) }

        for step in run.steps {
            let round = step.round.flatMap { round in (step.rounds ?? 1) > 1 ? " (\(round))" : nil } ?? ""
            if let metric = step.step.metric, let value = run.values[step.answerKey] {
                answers.append(Row(id: "v" + step.answerKey, title: metric.title + round, value: metric.text(value), symbol: metric.symbol))
            }
            if let answer = run.answers[step.answerKey] {
                answers.append(Row(id: "a" + step.answerKey, title: step.headline + round, value: answer, symbol: "text.bubble"))
            }
        }
    }
}
