import Foundation
import CircleCore
import HeraBase
import HeraPrograms
import HeraSleep

/// What one person sees of another: the content of a parcel. Has no field for anything that must not be shared, says nothing about
/// what is switched off, and names no time zone, place, device or app.
public struct CircleCard: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable { case sharing, paused, ended }

    /// Last night, in minutes after falling asleep.
    public struct Night: Codable, Equatable, Sendable {
        public struct Part: Codable, Equatable, Sendable {
            public var stage: SleepStageKind
            public var from: Int
            public var to: Int
        }

        public var day: DayKey
        /// On the clock of the person who slept.
        public var fellAsleep: ClockTime
        public var asleep: Int
        public var need: Int
        public var parts: [Part]
    }

    /// Without the title: "Beine mit Jonas" was never meant for others.
    public struct Workout: Codable, Equatable, Sendable {
        public var kind: ActivityKind
        public var day: DayKey
        public var start: ClockTime
        public var minutes: Int
        public var meters: Int?
    }

    /// How far, but never the value itself.
    public struct Goal: Codable, Equatable, Sendable {
        public var title: String
        public var metric: MetricID
        public var percent: Int
        public var by: DayKey?
    }

    /// Raised only when an old app would show something wrong. New fields don't need it.
    public static let version = 1
    public static let mostWorkouts = 20, mostGoals = 10, longestTitle = 60
    /// Older ones are deleted on both sides and on the relay.
    public static let keptDays = 30

    public var version = Self.version
    public var state: State
    public var name: String
    public var made: Date
    public var day: DayKey?
    public var series: [String: MetricSeries]
    public var night: Night?
    public var workouts: [Workout]
    public var goals: [Goal]
    /// The day somebody last waved.
    public var waved: DayKey?
    /// For the sender's own other devices, and only they can open it: `CircleLink.note`.
    public var note: Data?

    public init(state: State, name: String, made: Date) {
        self.state = state
        self.name = CircleName.clean(name)
        self.made = Date(timeIntervalSince1970: (made.timeIntervalSince1970 / 60).rounded(.down) * 60)
        series = [:]
        workouts = []
        goals = []
    }

    public subscript(metric: MetricID) -> MetricSeries { series[metric.rawValue] ?? MetricSeries() }
    public var metrics: [MetricID] { series.keys.compactMap(MetricID.init(rawValue:)).sorted { $0.rawValue < $1.rawValue } }
    public func isTooOld(at now: Date) -> Bool { now.timeIntervalSince(made) >= Double(Self.keptDays) * 86_400 }

    // MARK: Making

    /// The only place where own values go into a card.
    public static func make(name: String, choice: CircleChoice, records: [DayKey: DayRecord], series: [MetricID: MetricSeries],
                            goals: [(plan: GoalPlan, began: DayKey)], waved: DayKey? = nil, today: DayKey, now: Date) -> CircleCard {
        var card = CircleCard(state: .sharing, name: name, made: now)
        card.waved = waved
        // Somebody who shows nothing also doesn't say so with a date.
        guard !choice.isEmpty else { return card }
        card.day = today
        let days = today.lastDays(choice.span.rawValue)
        for metric in choice.topics.flatMap(\.metrics) {
            guard let own = series[metric] else { continue }
            let shown = MetricSeries(own.dictionary(from: days.first, to: today).mapValues { rounded($0, metric) })
            if !shown.isEmpty { card.series[metric.rawValue] = shown }
        }
        if choice.topics.contains(.night) { card.night = records[today]?.night.flatMap(Night.init) }
        if choice.topics.contains(.workouts) {
            card.workouts = days.suffix(7).reversed().flatMap { day in
                (records[day]?.workouts ?? []).sorted { $0.start > $1.start }.map { Workout($0, day: day, timeZone: records[day]?.timeZone ?? .current) }
            }.prefix(mostWorkouts).map { $0 }
        }
        if choice.topics.contains(.goals) {
            card.goals = goals.filter { choice.goals.contains($0.plan.key) }.prefix(mostGoals).compactMap { goal in
                GoalHelp.progress(goal.plan, series[goal.plan.metric] ?? MetricSeries(), began: goal.began, today: today).map {
                    Goal(title: short(goal.plan.title), metric: goal.plan.metric, percent: $0.isReached ? 100 : min(99, Int(($0.share * 100).rounded(.down))), by: goal.plan.by)
                }
            }
        }
        return card
    }

    /// As exact as the own screen shows it and no more.
    private static func rounded(_ value: Double, _ metric: MetricID) -> Double {
        let decimals: Int = switch metric.info.format {
        case .number(let decimals), .signed(let decimals): decimals
        case .duration, .clock: 0
        }
        let step = pow(10, Double(decimals))
        return (value * step).rounded() / step
    }

    private static func short(_ text: String) -> String { String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(longestTitle)) }

    // MARK: Sending and reading

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    /// Whoever sends this is a stranger to the code: everything is cut to size before it reaches a view.
    public static func read(_ data: Data, now: Date) throws -> CircleCard {
        struct Head: Decodable { var version: Int }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let head = try? decoder.decode(Head.self, from: data) else { throw CircleError.unreadable }
        guard head.version <= version else { throw CircleError.newerVersion }
        guard var card = try? decoder.decode(CircleCard.self, from: data) else { throw CircleError.unreadable }
        card.name = CircleName.clean(card.name)
        card.made = min(card.made, now)
        guard card.state == .sharing, let day = card.day else {
            var empty = CircleCard(state: card.state, name: card.name, made: card.made)
            empty.waved = card.state == .sharing ? card.waved : nil
            empty.note = card.note
            return empty
        }
        let first = day - (CircleSpan.quarter.rawValue - 1)
        var shown: [String: MetricSeries] = [:]
        for metric in CircleTopic.allMetrics {
            guard let series = card.series[metric.rawValue] else { continue }
            let range = metric.info.gauge, room = range.upperBound - range.lowerBound
            // A little outside the scale is normal, a million steps too many isn't.
            let values = series.dictionary(from: first, to: day).filter { $0.value > range.lowerBound - room * 5 && $0.value < range.upperBound + room * 5 }
            if !values.isEmpty { shown[metric.rawValue] = MetricSeries(values) }
        }
        card.series = shown
        card.night = card.night.flatMap(\.checked)
        card.workouts = card.workouts.filter { (0...7).contains(day - $0.day) && (0...1_440).contains($0.minutes) }.prefix(mostWorkouts).map { $0 }
        card.goals = card.goals.prefix(mostGoals).map { Goal(title: short($0.title), metric: $0.metric, percent: min(100, max(0, $0.percent)), by: $0.by) }
        return card
    }

    private enum Keys: String, CodingKey { case version, state, name, made, day, series, night, workouts, goals, waved, note }

    /// What an older app doesn't know (a new kind of workout, a new number) is left out, the rest still shows.
    public init(from decoder: Decoder) throws {
        struct Lenient<Value: Decodable>: Decodable {
            var value: Value?
            init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
        }
        let box = try decoder.container(keyedBy: Keys.self)
        version = try box.decode(Int.self, forKey: .version)
        state = try box.decode(State.self, forKey: .state)
        name = try box.decode(String.self, forKey: .name)
        made = try box.decode(Date.self, forKey: .made)
        day = try? box.decodeIfPresent(DayKey.self, forKey: .day)
        series = ((try? box.decodeIfPresent([String: Lenient<MetricSeries>].self, forKey: .series)) ?? [:])?.compactMapValues(\.value) ?? [:]
        night = try? box.decodeIfPresent(Night.self, forKey: .night)
        workouts = ((try? box.decodeIfPresent([Lenient<Workout>].self, forKey: .workouts)) ?? [])?.compactMap(\.value) ?? []
        goals = ((try? box.decodeIfPresent([Lenient<Goal>].self, forKey: .goals)) ?? [])?.compactMap(\.value) ?? []
        waved = try? box.decodeIfPresent(DayKey.self, forKey: .waved)
        note = try? box.decodeIfPresent(Data.self, forKey: .note)
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Keys.self)
        try box.encode(version, forKey: .version)
        try box.encode(state, forKey: .state)
        try box.encode(name, forKey: .name)
        try box.encode(made, forKey: .made)
        try box.encodeIfPresent(day, forKey: .day)
        if !series.isEmpty { try box.encode(series, forKey: .series) }
        try box.encodeIfPresent(night, forKey: .night)
        if !workouts.isEmpty { try box.encode(workouts, forKey: .workouts) }
        if !goals.isEmpty { try box.encode(goals, forKey: .goals) }
        try box.encodeIfPresent(waved, forKey: .waved)
        try box.encodeIfPresent(note, forKey: .note)
    }
}

extension CircleCard.Night {
    private static let mostParts = 200

    init?(_ night: SleepNight) {
        let zone = TimeZone(identifier: night.timeZoneID) ?? .current
        func minute(_ date: Date) -> Int { Int((date.timeIntervalSince(night.fellAsleep) / 60).rounded()) }
        day = night.day
        fellAsleep = ClockTime(night.fellAsleep, timeZone: zone)
        asleep = Int(night.asleepMinutes.rounded())
        need = night.need.totalMinutes
        parts = night.spans.filter { $0.stage != .inBed && $0.end > night.fellAsleep && $0.start < night.wokeUp }
            .map { Part(stage: $0.stage, from: max(0, minute($0.start)), to: minute(min($0.end, night.wokeUp))) }.filter { $0.to > $0.from }
        guard asleep > 0 else { return nil }
    }

    var checked: Self? {
        guard (1...1_440).contains(asleep), (0...1_440).contains(need) else { return nil }
        var night = self
        night.parts = parts.filter { $0.from >= 0 && $0.to > $0.from && $0.to <= 1_440 }.prefix(Self.mostParts).map { $0 }
        return night
    }
}

extension CircleCard.Workout {
    init(_ workout: WorkoutRecord, day: DayKey, timeZone: TimeZone) {
        kind = workout.kind
        self.day = day
        start = ClockTime(workout.start, timeZone: timeZone)
        minutes = max(1, Int((workout.end.timeIntervalSince(workout.start) / 60).rounded()))
        meters = workout.distanceMeters.flatMap { $0 >= 100 && $0 < 1_000_000 ? Int(($0 / 100).rounded()) * 100 : nil }
    }
}
