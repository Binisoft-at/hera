import Foundation
import HeraBase

/// What the player, the screen or the watch has to do after the clock moved on.
public enum SessionEvent: Equatable, Sendable {
    /// A step begins: play its audio, show its text, tap the wrist.
    case step(Int)
    case finished
}

/// Runs a session step by step: which step, how long still, what was counted and answered.
/// Pure state with the time as a parameter, so phone, watch and audio player share it, it survives a restart, and tests need no waiting.
public struct SessionRun: Codable, Hashable, Sendable {
    public enum Phase: String, Codable, Sendable { case ready, running, paused, finished }

    public let item: ProgramItem
    public private(set) var steps: [RunStep]
    public private(set) var phase: Phase
    /// Index of the current step.
    public private(set) var index: Int
    /// Time spent in the current step before the last pause.
    private var spent: Double
    /// Since when the clock runs; nil = it stands still.
    private var since: Date?
    public private(set) var startedAt: Date?
    public private(set) var endedAt: Date?
    /// Steps that were completed, by index.
    public private(set) var completed: Set<Int>
    /// Repetitions, by answer key.
    public private(set) var counts: [String: Int]
    public private(set) var answers: [String: String]
    /// Measured values in the metric's own unit, by answer key.
    public private(set) var values: [String: Double]
    /// Time with the clock running, pauses left out.
    public private(set) var activeSeconds: Double

    /// - Parameters:
    ///   - style: the program's or the person's voice style, for the length of spoken text.
    public init(item: ProgramItem, style: VoiceStyle? = nil, language: SpeechLanguage) {
        self.item = item
        steps = RunStep.steps(of: item, style: style, language: language)
        phase = .ready
        index = 0
        spent = 0
        completed = []
        counts = [:]
        answers = [:]
        values = [:]
        activeSeconds = 0
    }

    public var current: RunStep? { steps.indices.contains(index) ? steps[index] : nil }
    public var following: RunStep? { steps.indices.contains(index + 1) ? steps[index + 1] : nil }

    // MARK: Clock

    /// Seconds in the current step.
    public func elapsed(_ now: Date) -> Double { spent + max(0, since.map { now.timeIntervalSince($0) } ?? 0) }

    /// Seconds until the step goes on by itself; nil when it waits for a tap.
    public func remaining(_ now: Date) -> Double? { current?.seconds.map { max(0, $0 - elapsed(now)) } }

    /// 0…1 inside the current step; nil when it has no length.
    public func stepProgress(_ now: Date) -> Double? {
        current?.seconds.map { $0 > 0 ? min(1, elapsed(now) / $0) : 1 }
    }

    /// Where the breath is; nil outside of paced breathing and while the voice still explains.
    public func breath(_ now: Date) -> BreathPattern.Moment? {
        guard let step = current, step.step.kind == .breathe, let pattern = step.step.breath, elapsed(now) >= step.leadIn else { return nil }
        return pattern.moment(at: elapsed(now) - step.leadIn)
    }

    /// Estimated time until the end of the session.
    public func remainingInSession(_ now: Date) -> Double {
        guard phase != .finished, let current else { return 0 }
        return max(0, current.estimatedSeconds - elapsed(now)) + steps.dropFirst(index + 1).reduce(0) { $0 + $1.estimatedSeconds }
    }

    // MARK: Control

    public mutating func start(_ now: Date) -> [SessionEvent] {
        guard phase == .ready else { return [] }
        startedAt = now
        guard !steps.isEmpty else { return end(now) }
        phase = .running
        since = now
        return [.step(0)]
    }

    /// Call it often, or once after a long time in the background: steps that are over are passed with the right times.
    public mutating func tick(_ now: Date) -> [SessionEvent] {
        var events: [SessionEvent] = []
        while phase == .running, let seconds = current?.seconds, let since, elapsed(now) >= seconds {
            // The next step begins when this one was over, not when the app noticed.
            let over = since.addingTimeInterval(max(0, seconds - spent))
            events += advance(at: over, isDone: true)
        }
        return events
    }

    public mutating func pause(_ now: Date) {
        guard phase == .running else { return }
        stop(now)
        phase = .paused
    }

    public mutating func resume(_ now: Date) {
        guard phase == .paused else { return }
        phase = .running
        since = now
    }

    /// The tap on "Next". It completes steps that wait for it and skips the rest of a timer.
    public mutating func next(_ now: Date) -> [SessionEvent] {
        guard phase == .running || phase == .paused, let current else { return [] }
        phase = .running
        // Nine tenths of a timer are the timer.
        let isDone = current.seconds.map { elapsed(now) >= $0 * 0.9 } ?? true
        return advance(at: now, isDone: isDone)
    }

    /// Back to the start of the step, or to the one before within its first three seconds, like a music player.
    public mutating func previous(_ now: Date) -> [SessionEvent] {
        guard phase == .running || phase == .paused else { return [] }
        let isEarly = elapsed(now) < 3
        stop(now)
        if isEarly, index > 0 { index -= 1 }
        completed.remove(index)
        spent = 0
        since = now
        phase = .running
        return [.step(index)]
    }

    /// Ends early. What was done stays done.
    public mutating func finish(_ now: Date) -> [SessionEvent] {
        guard phase == .running || phase == .paused else { return [] }
        return end(now)
    }

    /// The real length of the voice, once the audio is there. The step never ends in the middle of a sentence.
    public mutating func speechTakes(_ seconds: Double, step: Int) {
        guard steps.indices.contains(step), seconds.isFinite, seconds > 0, step >= index else { return }
        var run = steps[step]
        switch run.step.kind {
        case .timer, .rest, .audio: run.seconds = max(run.step.seconds ?? 0, seconds)
        case .breathe:
            run.seconds = run.seconds.map { $0 - run.leadIn + seconds }
            run.leadIn = seconds
        case .instruction, .count, .measure, .question, .check: break
        }
        run.speechSeconds = seconds
        steps[step] = run
    }

    private mutating func stop(_ now: Date) {
        guard let since else { return }
        let seconds = max(0, now.timeIntervalSince(since))
        spent += seconds
        activeSeconds += seconds
        self.since = nil
    }

    private mutating func advance(at now: Date, isDone: Bool) -> [SessionEvent] {
        stop(now)
        if isDone { completed.insert(index) }
        guard index + 1 < steps.count else { return end(now) }
        index += 1
        spent = 0
        since = now
        return [.step(index)]
    }

    private mutating func end(_ now: Date) -> [SessionEvent] {
        stop(now)
        phase = .finished
        endedAt = now
        return [.finished]
    }

    // MARK: Input

    /// Adds repetitions; returns the new number. Never below zero.
    @discardableResult
    public mutating func count(_ change: Int = 1) -> Int {
        guard let current else { return 0 }
        let count = min(max((counts[current.answerKey] ?? 0) + change, 0), HeraFileFormat.Limit.count)
        counts[current.answerKey] = count
        return count
    }

    public mutating func answer(_ text: String) {
        guard let current else { return }
        answers[current.answerKey] = text.isEmpty ? nil : text
    }

    /// A measured value in the metric's own unit; nil takes it back.
    public mutating func measure(_ value: Double?) {
        guard let current else { return }
        values[current.answerKey] = value.flatMap { $0.isFinite ? $0 : nil }
    }

    // MARK: Result

    /// done = to the end or at least 80 % of the steps, partly = at least a quarter. Less is not worth an entry.
    public var result: DoneMark.State? {
        guard phase == .finished, !steps.isEmpty else { return nil }
        let share = Double(completed.count) / Double(steps.count)
        return share >= 0.8 ? .done : share >= 0.25 ? .partly : nil
    }

    /// What was measured, ready to be saved.
    public func measurements(on day: DayKey, time: ClockTime? = nil) -> [MeasurementEntry] {
        steps.compactMap { step in
            guard let metric = step.step.metric, let value = values[step.answerKey] else { return nil }
            return MeasurementEntry(metric: metric, day: day, time: time, value: value)
        }
    }

    /// The mark for the plan, with all answers; nil when too little was done.
    public func mark(for planned: PlannedItem) -> DoneMark? {
        guard let result else { return nil }
        var all = answers
        for (key, count) in counts where all[key] == nil { all[key] = "\(count)" }
        for (key, value) in values where all[key] == nil { all[key] = PlanNumber.code(value) }
        let value = planned.item.metric.flatMap { metric in steps.last { $0.step.metric == metric && values[$0.answerKey] != nil }.flatMap { values[$0.answerKey] } }
        return planned.mark(result, value: value, seconds: activeSeconds.rounded(), answers: all, at: endedAt)
    }
}
