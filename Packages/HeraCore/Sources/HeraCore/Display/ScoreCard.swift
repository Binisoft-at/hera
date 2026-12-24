import Foundation
import HeraBase
import HeraLoad
import HeraReadiness
import HeraSleep

/// A score as people read it: number, word, one sentence and the reasons. The phone, the Mac, the watch, the widgets and
/// the buddy all take their words from here, so nobody calls the same number "good" in one place and "medium" in another.
public struct ScoreCard: Equatable, Identifiable, Sendable {
    public struct Row: Equatable, Identifiable, Sendable {
        /// `ScoreDriver.id`
        public var id: String
        public var title: String
        /// "50 ms"; nil when it was not measured.
        public var value: String?
        /// "usually 43 ms"
        public var typical: String?
        /// The same with a sign instead of the word.
        public var usual: Stat?
        public var detail: String
        /// Whole points this added to or took from the score. nil when points say nothing here.
        public var points: Int?
        /// 0…100, how well this part went. nil when the engine doesn't grade it.
        public var quality: Double?
        /// The page behind the row.
        public var metric: MetricID?
        public var workoutID: UUID?
        public var isAvailable: Bool

        public init(id: String, title: String, value: String? = nil, typical: String? = nil, usual: Stat? = nil, detail: String = "", points: Int? = nil,
                    quality: Double? = nil, metric: MetricID? = nil, workoutID: UUID? = nil, isAvailable: Bool = true) {
            self.id = id
            self.title = title
            self.value = value
            self.typical = typical
            self.usual = usual
            self.detail = detail
            self.points = points
            self.quality = quality
            self.metric = metric
            self.workoutID = workoutID
            self.isAvailable = isAvailable
        }
    }

    public var result: ScoreResult
    /// "High". Empty without a number.
    public var word: String
    public var summary: String
    /// In the order of the page; what was not measured comes last. For the most important one see `reasons`.
    public var rows: [Row]

    public var id: ScoreKind { result.kind }
    public var kind: ScoreKind { result.kind }
    /// "74%" or "–".
    public var valueText: String { result.kind.metric.text(result.value) }
    /// "learning 3/7", "so far" while the day runs; nil when there is nothing to add.
    public var stateText: String? { result.state.longNote }
    /// The same in words, for VoiceOver.
    public var spokenNote: String? { result.state.spokenNote }

    public init(result: ScoreResult, word: String, summary: String, rows: [Row]) {
        self.result = result
        self.word = word
        self.summary = summary
        self.rows = rows
    }
}

public extension ScoreCard {
    /// What was measured, the most important one first: a small widget shows only that one, and the watch no more than five. Sleep and nutrition
    /// keep the order of their page, because their points say what is missing to 100 and not what made the score.
    var reasons: [Row] {
        let known = rows.filter(\.isAvailable)
        guard kind != .sleep, kind != .nutrition else { return known }
        // With the same points, the one that stands first on the page.
        return known.enumerated().sorted { (abs($0.element.points ?? 0), $1.offset) > (abs($1.element.points ?? 0), $0.offset) }.map(\.element)
    }

    /// Parts that can't be judged for one and the same reason.
    struct Gap: Equatable, Identifiable, Sendable {
        public var reason: String
        public var rows: [Row]
        public var id: String { reason }
        public var names: String { rows.map(\.title).joined(separator: ", ") }
    }

    /// Two or more parts with the same reason, so it is said once with their names instead of again in every row.
    var gaps: [Gap] {
        var gaps: [Gap] = []
        for row in rows where !row.isAvailable && !row.detail.isEmpty {
            if let index = gaps.firstIndex(where: { $0.reason == row.detail }) { gaps[index].rows.append(row) } else { gaps.append(Gap(reason: row.detail, rows: [row])) }
        }
        return gaps.filter { $0.rows.count > 1 }
    }
}

public extension ScoreState {
    /// A note next to the number, for VoiceOver `spokenNote`.
    var longNote: String? {
        switch self {
        case .provisional: tr("so far", "bisher")
        case .tooEarly(let have, let need): "\(have)/\(need)"
        case .calibrating(let have, let need): tr("learning \(have)/\(need)", "lernt noch \(have)/\(need)")
        default: spokenNote
        }
    }

    /// The same note in words.
    var spokenNote: String? {
        switch self {
        case .ready: nil
        case .provisional: tr("So far today", "Bis jetzt heute")
        case .tooEarly(let have, let need): tr("\(have) of \(need) so far", "Bisher \(have) von \(need)")
        case .calibrating(let have, let need): tr("Still learning, day \(have) of \(need)", "Lernt noch, Tag \(have) von \(need)")
        case .partial: tr("Some data is missing", "Ein Teil der Daten fehlt")
        case .noData(let reason): reason.text
        }
    }
}

public extension DayRecord {
    /// `workoutNames`: names the person or George gave to workouts.
    func card(_ kind: ScoreKind, workoutNames: [UUID: String] = [:]) -> ScoreCard {
        switch kind {
        case .strain: strainCard(workoutNames)
        case .recovery:
            ScoreCard(result: recovery.score, word: recovery.band?.title ?? "", summary: isNightRunning == true ? Self.inTheMorning : recovery.summary,
                      rows: recoveryRows)
        case .sleep: sleepCard
        case .stress:
            ScoreCard(result: stress.score, word: stress.band?.title ?? "", summary: stress.summary,
                      rows: rows(stress.score, stress.explanations, stress.pointRows))
        case .energy:
            ScoreCard(result: energy.score, word: energy.band?.title ?? "", summary: energy.summary,
                      rows: energyRows)
        case .nutrition: nutritionCard
        }
    }

    /// Fixed from noon on. When the night got another score after that, the name says which one this is.
    private var recoveryRows: [ScoreCard.Row] {
        rows(recovery.score, recovery.explanations, recovery.pointRows).map { row in
            guard row.id == RecoveryDriver.sleep.rawValue, sleepScoreNote != nil else { return row }
            var row = row
            row.title = tr("Sleep score that morning", "Schlafwert vom Morgen")
            return row
        }
    }

    /// The model counts in quarter hours. Where another page has the exact number, the row shows that one.
    private var energyRows: [ScoreCard.Row] {
        rows(energy.score, energy.explanations, energy.pointRows).map { row in
            var row = row
            guard row.isAvailable else { return row }
            switch EnergyDriver(rawValue: row.id) {
            case .charge:
                guard let night else { break }
                let slept = HeraFormat.duration(minutes: night.asleepMinutes), nap = naps.reduce(0) { $0 + $1.asleepMinutes }
                let napText = HeraFormat.duration(minutes: nap)
                row.value = nap < 1 ? slept : tr("\(slept) and a nap of \(napText)", "\(slept) und Nickerchen \(napText)")
            case .strain: row.value = strain.score.value.map { MetricID.strain.text($0) }
            default: break
            }
            return row
        }
    }

    private func strainCard(_ names: [UUID: String]) -> ScoreCard {
        let score = strain.score
        let parts = Dictionary(strain.parts.map { ($0.id, $0) }) { a, _ in a }
        let kinds = Dictionary(workouts.map { ($0.id, $0) }) { a, _ in a }
        var all = names
        for workout in workouts where all[workout.id] == nil { all[workout.id] = workout.title }
        let points = StrainText.points(in: score)
        let rows = score.drivers.map { driver in
            let part = parts[driver.id], id = StrainText.workoutID(of: driver)
            var details = [part.flatMap { $0.minutes >= 1 && !$0.isEveryday ? HeraFormat.duration(minutes: $0.minutes) : nil },
                           part.flatMap(StrainText.note)].compactMap { $0 }
            if part?.isEveryday == true, let steps = values[.steps] { details.insert(tr("\(MetricID.steps.text(steps, withUnit: false)) steps", "\(MetricID.steps.text(steps, withUnit: false)) Schritte"), at: 0) }
            return ScoreCard.Row(id: driver.id, title: StrainText.title(for: driver, names: all), value: StrainText.value(for: driver, in: score),
                                 detail: details.joined(separator: " · "), points: points[driver.id],
                                 metric: id == nil ? driver.metric : nil, workoutID: id.flatMap { kinds[$0] == nil ? nil : $0 },
                                 isAvailable: driver.isAvailable)
        }
        let summary = strain.loadPoints.map { target.text(points: $0) } ?? score.state.spokenNote.map { $0 + "." } ?? ""
        return ScoreCard(result: score, word: score.value.map { StrainLevel(strain: $0).title } ?? "", summary: summary, rows: rows)
    }

    private static var inTheMorning: String { tr("Sleep and Recovery come in the morning.", "Schlaf und Erholung kommen am Morgen.") }

    private var sleepCard: ScoreCard {
        guard let night else {
            let missing = result(.sleep)
            let summary = isNightRunning == true ? Self.inTheMorning
                : inBedOnly?.explanation ?? tr("No sleep was recorded last night.", "Für letzte Nacht wurde kein Schlaf aufgezeichnet.")
            return ScoreCard(result: missing, word: "", summary: summary, rows: [])
        }
        let rows = night.score.drivers.compactMap { driver -> ScoreCard.Row? in
            guard let id = SleepDriver(rawValue: driver.id) else { return nil }
            let text = night.text(for: id)
            return ScoreCard.Row(id: driver.id, title: text.title, value: driver.isAvailable ? text.value : nil, detail: text.explanation,
                                 // Without a weight nobody here knows how many points a grade of Serena is worth.
                                 points: driver.isAvailable && driver.weight > 0 ? Int(driver.effect.rounded()) : nil, quality: night.quality(id), metric: id.metric,
                                 isAvailable: driver.isAvailable)
        }
        return ScoreCard(result: night.score, word: night.band.title, summary: night.headline, rows: rows)
    }

    private var nutritionCard: ScoreCard {
        let possible = NutritionPart.possible
        let rows = nutrition.score.drivers.compactMap { driver -> ScoreCard.Row? in
            if !driver.isAvailable, let part = NutritionPart(rawValue: driver.id), !possible.contains(part) { return nil }
            guard let text = nutrition.text(for: driver) else { return nil }
            return ScoreCard.Row(id: driver.id, title: text.title, value: driver.isAvailable ? text.value : nil, detail: text.explanation,
                                 points: driver.isAvailable ? Int(driver.effect.rounded()) : nil, quality: nutrition.quality(driver), metric: driver.metric,
                                 isAvailable: driver.isAvailable)
        }
        return ScoreCard(result: nutrition.score, word: nutrition.band?.title ?? "", summary: nutrition.headline, rows: rows.sorted { $0.isAvailable && !$1.isAvailable })
    }

    /// `points` add up to the score; a reason that isn't in there added nothing.
    private func rows(_ score: ScoreResult, _ texts: [DriverExplanation], _ points: [PointRow]) -> [ScoreCard.Row] {
        let drivers = Dictionary(score.drivers.map { ($0.id, $0) }) { a, _ in a }
        let whole = Dictionary(points.map { ($0.id, $0.points) }) { a, _ in a }
        let rows = texts.map { text in
            let driver = drivers[text.id], isThere = (driver?.isAvailable ?? false) && score.value != nil
            return ScoreCard.Row(id: text.id, title: text.title, value: text.value, typical: text.typical, usual: text.usual,
                                 detail: text.detail, points: isThere ? whole[text.id] ?? 0 : nil, metric: driver?.metric, isAvailable: driver?.isAvailable ?? false)
        }
        return rows.filter(\.isAvailable) + rows.filter { !$0.isAvailable }
    }
}
