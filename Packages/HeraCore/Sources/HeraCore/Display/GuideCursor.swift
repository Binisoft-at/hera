import Foundation

/// Plays the sounds of one step in order. The session's clock drives it, so a pause costs nothing and a skipped step can't leave a voice behind.
/// It only decides; the app speaks, rings and breathes.
public struct GuideCursor: Sendable {
    public enum Action: Equatable, Sendable {
        case say(SpeechClip)
        case bell
        /// A new part of the breath begins. The first breaths are spoken, the others get a soft tone.
        case breath(BreathPhase, isSpoken: Bool)
    }

    /// Where it stands, for a session that is closed and goes on later.
    public struct Place: Codable, Equatable, Sendable {
        var index: Int
        var begun: Double
        var explainedAt: Double?
    }

    /// Room for the first bell before the voice begins.
    static let afterBell = 1.6

    /// What is being said, for the screen.
    public private(set) var caption: String?
    /// Second of the step in which everything was said. After that comes only the breathing of the step, or nothing. nil while words are still to come.
    public private(set) var explainedAt: Double?
    public var isExplained: Bool { explainedAt != nil }

    private let events: [GuideEvent]
    private var bells: [Double]
    private let hasEndBell: Bool
    /// Events before this one belong to the explanation.
    private let explanation: Int
    private var index = 0
    /// Second of the step in which the current event began.
    private var begun: Double
    private var hasBegun = false
    private var lastBreath: (cycle: Int, phase: BreathPhase)?

    public init(_ segment: AudioGuide.Segment) {
        events = segment.events
        let end = segment.step.seconds ?? segment.step.speechSeconds
        // A bell at the end belongs to the end, also when the voice takes longer than expected.
        hasEndBell = segment.bells.last.map { $0 >= end - 0.01 && ($0 > 0 || segment.bells.count > 1) } ?? false
        bells = hasEndBell ? Array(segment.bells.dropLast()) : segment.bells
        var isPaced = false
        if segment.step.step.kind == .breathe, case .breathe? = events.last { isPaced = true }
        explanation = isPaced ? events.count - 1 : events.count
        begun = 0
        if case .speak? = events.first, bells.first == 0 { begun = Self.afterBell }
        if explanation == 0 { explainedAt = 0 }
    }

    public var place: Place { Place(index: index, begun: begun, explainedAt: explainedAt) }

    /// Goes on in the middle of a step: the sentence that was cut off comes again, everything before it doesn't, and no bell rings twice.
    public init(_ segment: AudioGuide.Segment, at place: Place, elapsed: Double) {
        self.init(segment)
        guard place.index >= 0, place.index <= events.count, place.begun <= elapsed + Self.afterBell else { return }
        index = place.index
        begun = place.begun
        explainedAt = place.explainedAt
        bells.removeAll { $0 < elapsed }
    }

    /// Everything that begins until now.
    /// - Parameters:
    ///   - elapsed: seconds in the step, pauses left out.
    ///   - isSpeaking: the last clip is still being heard.
    public mutating func advance(to elapsed: Double, isSpeaking: Bool) -> [Action] {
        var actions: [Action] = []
        while let bell = bells.first, elapsed >= bell {
            actions.append(.bell)
            bells.removeFirst()
        }
        while index < events.count, elapsed >= begun {
            switch events[index] {
            case .speak(let clip, let minimum):
                if !hasBegun {
                    hasBegun = true
                    caption = clip.text
                    actions.append(.say(clip))
                    return actions
                }
                guard !isSpeaking, elapsed - begun >= minimum else { return actions }
                // Counted beats keep their rhythm; everything else goes on when the voice is ready.
                go(minimum > 0 ? max(begun + minimum, elapsed - 0.3) : elapsed)
            case .silence(let seconds):
                guard elapsed - begun >= seconds else { return actions }
                go(begun + seconds)
            case .bell:
                actions.append(.bell)
                go(begun)
            case .breathe(let pattern, let seconds, let spoken):
                caption = nil
                guard elapsed - begun < seconds else {
                    lastBreath = nil
                    go(begun + seconds)
                    continue
                }
                let moment = pattern.moment(at: elapsed - begun)
                guard lastBreath.map({ $0.cycle != moment.cycle || $0.phase != moment.phase }) ?? true else { return actions }
                lastBreath = (moment.cycle, moment.phase)
                actions.append(.breath(moment.phase, isSpoken: moment.cycle < spoken))
                return actions
            }
        }
        if index >= events.count { caption = nil }
        return actions
    }

    /// When the step is over.
    public mutating func leave() -> [Action] {
        index = events.count
        caption = nil
        return hasEndBell ? [.bell] : []
    }

    /// Where the breath is, also inside a spoken text with `[breathe …]`. nil while there is nothing to breathe along.
    public func breath(at elapsed: Double) -> BreathPattern.Moment? {
        guard events.indices.contains(index), case .breathe(let pattern, let seconds, _) = events[index], elapsed >= begun, elapsed - begun < seconds else { return nil }
        return pattern.moment(at: elapsed - begun)
    }

    private mutating func go(_ time: Double) {
        index += 1
        begun = time
        hasBegun = false
        if explainedAt == nil, index >= explanation { explainedAt = time }
    }
}
