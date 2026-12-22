import Foundation
import HeraBase

public enum BreathPhase: String, Codable, CaseIterable, Sendable {
    case inhale, topUp, holdIn, exhale, holdOut

    /// Short enough to be spoken inside a two-second phase.
    public var title: String {
        switch self {
        case .inhale: tr("Breathe in", "Einatmen")
        case .topUp: tr("A little more", "Noch etwas ein")
        case .holdIn: tr("Hold", "Halten")
        case .exhale: tr("Breathe out", "Ausatmen")
        case .holdOut: tr("Rest", "Ruhen")
        }
    }
}

/// A breathing rhythm in seconds: in, hold, out, hold. "4-7-8", "4-4-4-4", "5.5-5.5" (in and out), "2+1-0-6" (a second small breath in).
/// The same notation as in Maria.
public struct BreathPattern: TextCoded {
    public let inhale: Double
    public let topUp: Double
    public let holdIn: Double
    public let exhale: Double
    public let holdOut: Double

    /// Longest single phase. Longer holds don't belong into a program that someone else wrote.
    public static let longestPhase = 20.0

    /// nil when a phase is negative, too long, or in and out are missing.
    public init?(inhale: Double, topUp: Double = 0, holdIn: Double = 0, exhale: Double, holdOut: Double = 0) {
        let phases = [inhale, topUp, holdIn, exhale, holdOut]
        guard phases.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= Self.longestPhase }), inhale >= 1, exhale >= 1 else { return nil }
        self.inhale = inhale
        self.topUp = topUp
        self.holdIn = holdIn
        self.exhale = exhale
        self.holdOut = holdOut
    }

    public init?(code: String) {
        let text = code.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
        if text.contains("in") || text.contains("ein") {
            self.init(words: text)
            return
        }
        let parts = text.split { "-/:|; x".contains($0) }.map(String.init)
        guard (1...4).contains(parts.count) else { return nil }
        let first = parts[0].split(separator: "+").map { PlanNumber.parse(String($0)) }
        let rest = parts.dropFirst().compactMap { PlanNumber.parse($0) }
        guard rest.count == parts.count - 1, (1...2).contains(first.count), let inhale = first[0] else { return nil }
        var topUp = 0.0
        if first.count == 2 {
            guard let more = first[1] else { return nil }
            topUp = more
        }
        switch rest.count {
        case 0: self.init(inhale: inhale, topUp: topUp, exhale: inhale)
        case 1: self.init(inhale: inhale, topUp: topUp, exhale: rest[0])
        case 2: self.init(inhale: inhale, topUp: topUp, holdIn: rest[0], exhale: rest[1])
        default: self.init(inhale: inhale, topUp: topUp, holdIn: rest[0], exhale: rest[1], holdOut: rest[2])
        }
    }

    /// "in 4 hold 7 out 8", "ein 4, halten 7, aus 8".
    private init?(words text: String) {
        var inhale: Double?, exhale: Double?, holdIn = 0.0, holdOut = 0.0
        var word = ""
        for token in text.split(whereSeparator: { " -/,;·".contains($0) }).map(String.init) {
            // "4s" is a number with its unit.
            guard let value = PlanNumber.parse(token.hasSuffix("s") ? String(token.dropLast()) : token) else { word = token; continue }
            switch word {
            case "in", "inhale", "ein", "einatmen": inhale = value
            case "out", "exhale", "aus", "ausatmen": exhale = value
            case "hold", "halten", "pause": if exhale == nil { holdIn = value } else { holdOut = value }
            default: return nil
            }
        }
        guard let inhale, let exhale else { return nil }
        self.init(inhale: inhale, holdIn: holdIn, exhale: exhale, holdOut: holdOut)
    }

    /// Always all four parts, so nobody has to guess: "4-7-8-0".
    public var code: String {
        let first = topUp > 0 ? "\(PlanNumber.code(inhale))+\(PlanNumber.code(topUp))" : PlanNumber.code(inhale)
        return [first, PlanNumber.code(holdIn), PlanNumber.code(exhale), PlanNumber.code(holdOut)].joined(separator: "-")
    }

    public var cycleSeconds: Double { inhale + topUp + holdIn + exhale + holdOut }
    public var breathsPerMinute: Double { 60 / cycleSeconds }

    public var phases: [(phase: BreathPhase, seconds: Double)] {
        let all: [(phase: BreathPhase, seconds: Double)] = [(.inhale, inhale), (.topUp, topUp), (.holdIn, holdIn), (.exhale, exhale), (.holdOut, holdOut)]
        return all.filter { $0.seconds > 0 }
    }

    /// "In 4, hold 7, out 8".
    public var title: String {
        func n(_ value: Double) -> String { HeraFormat.number(value, decimals: value == value.rounded() ? 0 : 1) }
        var parts = [tr("In ", "Ein ") + n(inhale) + (topUp > 0 ? "+" + n(topUp) : "")]
        if holdIn > 0 { parts.append(tr("hold ", "halten ") + n(holdIn)) }
        parts.append(tr("out ", "aus ") + n(exhale))
        if holdOut > 0 { parts.append(tr("rest ", "ruhen ") + n(holdOut)) }
        return parts.joined(separator: ", ")
    }

    public struct Moment: Equatable, Sendable {
        public var phase: BreathPhase
        /// 0…1 through the phase.
        public var progress: Double
        public var secondsLeft: Double
        /// 0 = first breath.
        public var cycle: Int
        /// 0 = empty, 1 = full lungs, eased, for the breathing circle.
        public var fullness: Double
    }

    /// Where in the breath the person is after `seconds`.
    public func moment(at seconds: Double) -> Moment {
        let time = seconds.isFinite ? max(0, min(seconds, PlanDuration.longest)) : 0
        let cycle = Int(time / cycleSeconds)
        var rest = time - Double(cycle) * cycleSeconds
        var item = (phase: BreathPhase.inhale, seconds: inhale)
        let list = phases
        for (index, next) in list.enumerated() {
            item = next
            // Rounding can leave a tiny rest after the last phase, so the last one always ends the search.
            if rest < next.seconds || index == list.count - 1 { break }
            rest -= next.seconds
        }
        rest = min(max(rest, 0), item.seconds)
        let progress = rest / item.seconds
        return Moment(phase: item.phase, progress: progress, secondsLeft: item.seconds - rest, cycle: cycle,
                      fullness: fullness(item.phase, progress))
    }

    /// When each part of the breath begins, up to `end` seconds: for taps on the wrist, which have to come without a screen.
    public func changes(until end: Double) -> [(seconds: Double, phase: BreathPhase)] {
        var result: [(seconds: Double, phase: BreathPhase)] = [], time = 0.0
        let end = min(end, PlanDuration.longest)
        while time < end {
            for next in phases where time < end {
                result.append((time, next.phase))
                time += next.seconds
            }
        }
        return result
    }

    private func fullness(_ phase: BreathPhase, _ progress: Double) -> Double {
        let eased = 0.5 - 0.5 * cos(Double.pi * progress)
        // With a second breath in, the first one stops at 85 % so the second is visible.
        let top = topUp > 0 ? 0.85 : 1.0
        switch phase {
        case .inhale: return top * eased
        case .topUp: return top + (1 - top) * eased
        case .holdIn: return 1
        case .exhale: return 1 - eased
        case .holdOut: return 0
        }
    }
}
