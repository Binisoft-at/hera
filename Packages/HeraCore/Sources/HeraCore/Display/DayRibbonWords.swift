import Foundation
import HeraBase

/// The few words and numbers around a day ribbon.
public extension DayRibbon.Phase {
    /// The app may know a better name for a workout than its kind.
    var title: String {
        if isPlanned { return tr("Planned bedtime", "Geplante Schlafenszeit") }
        return switch kind {
        case .sleep: tr("Night", "Nacht")
        case .nap: tr("Nap", "Nickerchen")
        case .workout: name ?? ActivityKind.other.title
        case .mindful: tr("Mindful", "Achtsam")
        case .active: tr("On the move", "In Bewegung")
        case .tense: tr("High stress", "Hoher Stress")
        }
    }

    var symbol: String {
        if isPlanned { return "moon.fill" }
        return switch kind {
        case .sleep: "moon.zzz.fill"
        case .nap: "bed.double.fill"
        case .workout: (activity ?? .other).symbol
        case .mindful: "brain.head.profile"
        case .active: "figure.walk"
        case .tense: ScoreKind.stress.symbol
        }
    }

    /// The page behind it. nil for a workout, which has one of its own.
    var metric: MetricID? {
        switch kind {
        case .sleep: .sleepScore
        case .nap: .napMinutes
        case .workout: nil
        case .mindful: .mindfulMinutes
        case .active: .steps
        case .tense: .stress
        }
    }
}

public extension DayRibbon {
    /// "+64", "−23", "+0,6": what the phase did. Where that can't be said, its average or how long it took.
    func number(_ phase: Phase) -> String {
        if let change = phase.change { return Self.signed(change) }
        if let average = phase.average { return "Ø\u{00A0}" + HeraFormat.number(average) }
        return HeraFormat.duration(minutes: phase.asleepMinutes ?? phase.end.timeIntervalSince(phase.start) / 60)
    }

    /// "Strength training, 11:36 to 12:32, energy minus 23 points" for VoiceOver.
    func spoken(_ phase: Phase, name: String? = nil) -> String {
        let from = ClockTime(phase.start, timeZone: timeZone).text, to = ClockTime(phase.end, timeZone: timeZone).text
        var parts = [name ?? phase.title, tr("\(from) to \(to)", "\(from) bis \(to)")]
        if let change = phase.change {
            let points = HeraFormat.number(abs(change), decimals: abs(change) < 0.95 ? 1 : 0)
            parts.append(change < 0 ? tr("\(title) minus \(points) points", "\(title) minus \(points) Punkte") : tr("\(title) plus \(points) points", "\(title) plus \(points) Punkte"))
        } else if let average = phase.average {
            parts.append(tr("average \(HeraFormat.number(average))", "Durchschnitt \(HeraFormat.number(average))"))
        }
        return parts.joined(separator: ", ")
    }

    var title: String {
        switch topic {
        case .energy: ScoreKind.energy.title
        case .stress: ScoreKind.stress.title
        case .strain: ScoreKind.strain.title
        case .heart: tr("Heart rate", "Puls")
        case .caffeine: MetricID.caffeine.title
        }
    }

    /// Whole points; below one a decimal, because ten quiet minutes give 1 and not 0.
    static func signed(_ value: Double) -> String {
        let text = HeraFormat.number(abs(value), decimals: abs(value) < 0.95 ? 1 : 0)
        return (value < 0 ? "−" : "+") + text
    }
}
