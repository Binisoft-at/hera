import Foundation
import HeraBase
import HeraBuddy

public extension HealthHistory {
    /// For the buddy. The ids begin with "health.".
    var buddyFacts: [BuddyFact] {
        guard let today else { return [] }
        func words(_ id: String, _ label: LocalText, _ text: LocalText) -> BuddyFact { BuddyFact(id: "health." + id, label: label, format: .words(text), day: today.day) }
        var facts: [BuddyFact] = []
        if let value = today.value {
            facts.append(BuddyFact(id: "health.total", label: MetricID.healthScore.info.title, number: value, format: .metric(.healthScore), day: today.day, metric: .healthScore))
            if let word = today.word { facts.append(words("word", LocalText("Health Score in words", "Health Score in Worten"), LocalText.both { word.title })) }
            if let change { facts.append(BuddyFact(id: "health.change", label: LocalText("Health Score, change in four weeks", "Health Score, Änderung in vier Wochen"),
                                                   number: change, format: .signed(decimals: 0, unit: LocalText("", "")), day: today.day, metric: .healthScore)) }
        } else {
            facts.append(words("missing", MetricID.healthScore.info.title, daysToGo.map {
                LocalText("no number yet, about \($0) days to go", "noch keine Zahl, noch etwa \($0) Tage")
            } ?? LocalText("no number yet, too little is known", "noch keine Zahl, es ist zu wenig bekannt")))
        }
        for pillar in today.pillars {
            guard let value = pillar.value else { continue }
            facts.append(BuddyFact(id: "health.pillar.\(pillar.id.rawValue)", label: LocalText("Health Score, \(pillar.id.metric.info.title.en)", "Health Score, \(pillar.id.metric.info.title.de)"),
                                   number: value, format: .metric(pillar.id.metric), day: today.day, metric: pillar.id.metric))
        }
        for part in StandingPartID.allCases.compactMap({ today[$0] }) where part.share > 0 {
            guard let value = part.value else { continue }
            let title = LocalText.both { part.id.title }, name = part.source.app.map { "\($0.name), " } ?? ""
            facts.append(BuddyFact(id: "health.part.\(part.id.pillar.rawValue).\(part.id.rawValue)",
                                   label: LocalText("Part of the Health Score: \(name)\(title.en)", "Teil des Health Scores: \(name)\(title.de)"), number: value,
                                   format: .number(decimals: 0, unit: LocalText("", "")), day: today.day, metric: part.id.metric, importance: .background))
        }
        if let fitness {
            let text = LocalText.both { [HeraFormat.number(Double(fitness.score)), fitness.band, fitness.changeText].compactMap { $0 }.joined(separator: ", ") }
            facts.append(BuddyFact(id: "health.fitness", label: LocalText("Fitness Score from George", "Fitness Score von George"), format: .words(text), day: fitness.day))
        }
        for (index, step) in steps.enumerated() {
            facts.append(words("step.\(index + 1)", LocalText("Idea \(index + 1) for the Health Score", "Idee \(index + 1) für den Health Score"),
                               LocalText("\(step.title.shownEN). \(step.text.shownEN)", "\(step.title.shownDE). \(step.text.shownDE)")))
        }
        return facts
    }
}

private extension LocalText {
    /// A text that is only made in the language of the moment, in both.
    static func both(_ text: () -> String) -> LocalText {
        LocalText(HeraLanguage.$forced.withValue(false) { text() }, HeraLanguage.$forced.withValue(true) { text() })
    }
}

public extension HealthSource {
    /// The app that owns the part. nil for Hera's own.
    var app: SiblingApp? { if case .app(let app, _) = self { app } else { nil } }
    var day: DayKey? { if case .app(_, let day) = self { day } else { nil } }
}

public extension HealthHistory {
    /// How the total has moved in the last four weeks. nil when one of the two is missing.
    var change: Double? { before.flatMap { old in today?.value.flatMap { new in old.value.map { new - $0 } } } }

    /// The standing four weeks ago.
    var before: HealthStanding? { today.flatMap { today in standings.first { $0.day == today.day - 28 } } }

    /// The parts that moved it the most since then, the biggest first.
    var strongestChanges: [StandingChange] {
        guard let before, let today else { return [] }
        return HealthEngine.changes(from: before, to: today).filter { abs($0.points) >= 0.3 }.sorted { abs($0.points) > abs($1.points) }
    }
}

public extension StandingPart {
    /// What went in, without a line that only says the number of the part once more, as a score of the day does.
    var shownMeasures: [HealthMeasure] {
        guard measures.count == 1, let only = measures.first, only.kind == .metric, only.ownText == nil, only.points.rounded() == value?.rounded() else { return measures }
        return []
    }
}

public extension HealthMeasure {
    /// `valueText`, but nil when it is the number from 0 to 100 that stands next to it anyway.
    var ownText: String? {
        let shown = [HeraFormat.number(points), MetricID.recovery.text(points)]
        return valueText.flatMap { shown.contains($0) ? nil : $0 }
    }

    /// "8,200", "3h 30m a week", "1.5 days a week". nil when there is nothing to say but the points.
    var valueText: String? {
        guard let value else { return nil }
        switch (kind, id) {
        case (.metric, _): return metric?.text(value)
        case (.daysPerWeek, _):
            let days = HeraFormat.number(value, decimals: value.rounded() == value ? 0 : 1)
            return days == "1" ? tr("1 day a week", "1 Tag pro Woche") : tr("\(days) days a week", "\(days) Tage pro Woche")
        case (.minutesPerWeek, _): return tr("\(HeraFormat.duration(minutes: value)) a week", "\(HeraFormat.duration(minutes: value)) pro Woche")
        case (.gramsPerWeek, _): return tr("\(HeraFormat.number(value)) g a week", "\(HeraFormat.number(value)) g pro Woche")
        case (.points, _): return nil
        case (.answer, "ldl"): return HeraFormat.number(value, decimals: 1) + "\u{00A0}mmol/L"
        case (.answer, "hba1c"): return HeraFormat.number(value, decimals: 1) + tr("%", "\u{00A0}%")
        case (.answer, "waistRatio"): return HeraFormat.number(value, decimals: 2)
        case (.answer, _): return tr("\(HeraFormat.number(value, decimals: 1)) of 5", "\(HeraFormat.number(value, decimals: 1)) von 5")
        }
    }
}
