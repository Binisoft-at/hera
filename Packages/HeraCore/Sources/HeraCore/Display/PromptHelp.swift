import Foundation
import HeraBase
import HeraPrograms

public extension HeraPrompt {
    var symbol: String {
        switch self {
        case .full: "square.stack.3d.up.fill"
        case .training: "figure.run"
        case .sleep: "moon.fill"
        case .supplements: "pills.fill"
        case .audio: "waveform"
        case .habits: "checkmark.circle.fill"
        }
    }

    /// A complete file of this kind, the same one the prompt shows the other AI.
    func exampleFile(german: Bool) -> String {
        let text = text(german: german)
        guard let start = text.range(of: "```csv\n"), let end = text.range(of: "\n```", range: start.upperBound..<text.endIndex) else { return "" }
        return String(text[start.upperBound..<end.lowerBound]) + "\n"
    }

    /// The wish in the person's own words comes first, then what they chose to share.
    static func aboutMe(wish: String, facts: [PersonFact]) -> [String] {
        let wish = wish.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        return (wish.isEmpty ? [] : [tr("My wish: \(wish)", "Mein Wunsch: \(wish)")]) + facts.map(\.line)
    }
}

/// Something about the person that helps another AI to plan. Only added when they tick it.
public struct PersonFact: Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var value: String

    public var line: String { "\(title): \(value)" }

    /// What is known, from the profile, the last 30 days and the plans. Nothing is guessed.
    public static func known(profile: Profile, series: [MetricID: MetricSeries], goals: [String] = [], programs: [String] = [], today: DayKey) -> [PersonFact] {
        var facts: [PersonFact] = []
        func add(_ id: String, _ title: String, _ value: String?) {
            if let value, !value.isEmpty { facts.append(PersonFact(id: id, title: title, value: value)) }
        }
        func average(_ metric: MetricID, atLeast count: Int = 5) -> String? {
            guard let values = series[metric]?.dictionary(from: today - 30, to: today - 1).values, values.count >= count else { return nil }
            return metric.text(values.reduce(0, +) / Double(values.count))
        }
        add("age", tr("Age", "Alter"), profile.age(on: today).map { tr("\($0) years", "\($0) Jahre") })
        add("sex", tr("Sex", "Geschlecht"), profile.sex?.title)
        add("height", tr("Height", "Größe"), profile.heightCm.map { HeraFormat.number($0) + "\u{00A0}cm" })
        add("weight", tr("Weight", "Gewicht"), profile.weightKg.map { MetricID.weight.text($0) })
        add("vo2Max", MetricID.vo2Max.title, series[.vo2Max]?.latest(on: today, within: 90).map { MetricID.vo2Max.text($0.value) })
        let month = tr("30 day average", "Schnitt aus 30 Tagen")
        for metric in [MetricID.restingHeartRate, .hrv, .steps, .timeAsleep, .bedtime] { add(metric.rawValue, "\(metric.title) (\(month))", average(metric)) }
        if let minutes = series[.exerciseMinutes]?.dictionary(from: today - 28, to: today - 1).values, minutes.count >= 7 {
            add("training", tr("Training per week", "Training pro Woche"), HeraFormat.duration(minutes: (minutes.reduce(0, +) / Double(minutes.count) * 7).rounded()))
        }
        add("goals", tr("My goals", "Meine Ziele"), goals.prefix(5).joined(separator: ", "))
        add("programs", tr("Running programs", "Laufende Programme"), programs.prefix(5).joined(separator: ", "))
        return facts
    }
}
