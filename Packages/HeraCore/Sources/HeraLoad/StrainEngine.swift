import Foundation
import HeraBase

/// Strain: how much heart and muscles did on a day, 0…100.
///
/// Every minute with a raised pulse and movement adds load points, harder minutes add more. Gym sets add points too.
/// `Strain = 100 · (1 − e^(−points / 100))`, so it can't pass 100 and the last points are the hardest.
public enum StrainEngine {
    public static let version = "strain.v1"
    /// Driver ids that are not workouts.
    public static let everydayID = "everyday"
    public static let heartRateID = "heartRate"

    /// 100 points = 63 %: a hard hour lands in the sixties, a rest day at 5–20. Never personalised, so 60 % today means the
    /// same as last year; fitness shows as fewer points for the same run.
    static let scale = 100.0
    /// Differences below this are within the noise of any load measure (test–retest about 16 %). Don't comment on them.
    public static let smallestMeaningfulChange = 5.0
    static let curveStep = 15

    /// Load points → strain.
    public static func strain(points: Double) -> Double {
        points > 0 ? 100 * (1 - exp(-points / scale)) : 0
    }

    /// Strain → load points. 99.9 is the highest value that can be turned back.
    public static func points(strain: Double) -> Double {
        strain > 0 ? -scale * log(1 - min(strain, 99.9) / 100) : 0
    }

    // MARK: The day

    /// Scores one day. `previous` is needed for workouts and sleep that began before midnight; `sessions` can be George's
    /// whole history (sets without an effort rating are compared with the six weeks before).
    /// For many days build one `StrengthLog` and use the other overload.
    public static func day(_ day: HealthDay, previous: HealthDay? = nil, sessions: [StrengthSession], anchors: HeartAnchors,
                           profile: Profile, now: Date) -> StrainDay {
        self.day(day, previous: previous, strength: StrengthLog(sessions), anchors: anchors, profile: profile, now: now)
    }

    public static func day(_ day: HealthDay, previous: HealthDay? = nil, strength: StrengthLog, anchors: HeartAnchors,
                           profile: Profile, now: Date) -> StrainDay {
        DayScorer(day: day, previous: previous, log: strength, anchors: anchors, profile: profile, now: now).result()
    }

    /// Minutes that belong to Stress: outside workouts, not moving and below half of the heart rate reserve. The exact
    /// complement of the minutes Strain counts, one value per minute of the day (`HealthDay.minuteCount`).
    public static func restMask(_ day: HealthDay, previous: HealthDay? = nil, sessions: [StrengthSession],
                                anchors: HeartAnchors) -> [Bool] {
        restMask(day, previous: previous, strength: StrengthLog(sessions), anchors: anchors)
    }

    public static func restMask(_ day: HealthDay, previous: HealthDay? = nil, strength: StrengthLog,
                                anchors: HeartAnchors) -> [Bool] {
        let clock = DayClock(day, previous: previous)
        let activities = Activity.all(on: day, previous: previous, clock: clock, log: strength)
        let grid = MinuteGrid(day, clock: clock, activities: activities)
        return (0..<clock.count).map { !grid.counts($0, reserve: grid.heartRate[$0].map(anchors.reserve)) }
    }

    /// When the workouts of a day began and ended, pauses included. Sessions that only George knows are among them, so
    /// Stress can wait until the pulse has settled after those too.
    public static func workoutTimes(_ day: HealthDay, previous: HealthDay? = nil, strength: StrengthLog) -> [DateInterval] {
        Activity.all(on: day, previous: previous, clock: DayClock(day, previous: previous), log: strength).flatMap { activity -> [DateInterval] in
            guard let start = activity.parts.map(\.start).min(), let end = activity.parts.map(\.end).max() else { return activity.unrecorded }
            return [DateInterval(start: start, end: end)] + activity.unrecorded
        }
    }

    /// The workouts that began on a day, by start. A session that only George knows is one of them under its own id, so no
    /// list says "no workout" on a day whose Strain shows one.
    public static func workouts(_ day: HealthDay, previous: HealthDay? = nil, strength: StrengthLog) -> [WorkoutRecord] {
        let clock = DayClock(day, previous: previous)
        let fromGeorge = Activity.all(on: day, previous: previous, clock: clock, log: strength).compactMap { activity -> WorkoutRecord? in
            guard let session = activity.session, session.id == activity.id, session.start >= clock.interval.start else { return nil }
            let time = Activity.time(of: session)
            return WorkoutRecord(id: session.id, kind: activity.kind, start: time.start, end: time.end, effort: session.effort,
                                 sourceName: "George", georgeSessionID: session.id)
        }
        return fromGeorge.isEmpty ? day.workouts : (day.workouts + fromGeorge).sorted { $0.start < $1.start }
    }
}

/// Does the work for one day. A value type that lives for one call.
private struct DayScorer {
    let day: HealthDay
    let previous: HealthDay?
    let log: StrengthLog
    let anchors: HeartAnchors
    let profile: Profile
    let now: Date
    let clock: DayClock
    let activities: [Activity]
    let grid: MinuteGrid
    let curve: LoadCurve
    let maxMET: Double
    let weight: Double
    /// Minutes that are over. Nothing after them can count.
    let elapsed: Int

    /// Below this share of measured minutes a workout is estimated from effort, energy or type instead of scaled up.
    static let scalableCoverage = 0.5
    /// 2 points per 1,000 steps = 100 steps a minute at 11 MET.
    static let pointsPerThousandSteps = 2.0
    /// 10,000 steps are about 3.3 kcal per kg, so this gives the same 20 points.
    static let pointsPerKcalPerKg = 6.0
    /// With fewer minutes of pulse the day's totals say more than the minutes.
    static let minutesForMinuteScoring = 60
    /// A typical session has about 15 sets an hour; nobody does more than 25 good ones.
    static let setsPerMinute = 0.25, mostSetsFromDuration = 25.0
    /// Waking hours when no sleep was recorded (07:00–23:00), and the hours over which day totals are spread.
    static let assumedAwake = 420..<1_380
    /// Fewer minutes don't make a daytime average.
    static let minutesForDaytimeAverage = 60

    init(day: HealthDay, previous: HealthDay?, log: StrengthLog, anchors: HeartAnchors, profile: Profile, now: Date) {
        self.day = day
        self.previous = previous
        self.log = log
        self.anchors = anchors
        self.profile = profile
        self.now = now
        clock = DayClock(day, previous: previous)
        activities = Activity.all(on: day, previous: previous, clock: clock, log: log)
        grid = MinuteGrid(day, clock: clock, activities: activities)
        curve = LoadCurve(sex: profile.sex)
        maxMET = EffortEstimate.maxMET(vo2Max: profile.vo2Max)
        weight = EffortEstimate.weight(profile)
        let passed = now.timeIntervalSince(clock.start) / 60
        elapsed = passed.isNaN ? clock.count : Int(Stats.clamp(passed.rounded(.up), 0, Double(clock.count)))
    }

    // MARK: Heart

    /// Points of every minute for one set of anchors.
    struct Minutes {
        var points: [Double]
        var isEstimated: [Bool]
        /// Everyday points when only day totals exist. They have no time.
        var fromTotals = 0.0
        var measured = 0.0
        var estimated = 0.0
        var total: Double { measured + estimated }
    }

    /// Reserve for the missing minutes of a workout: effort, then energy, then the kind of sport.
    func assumedReserve(_ activity: Activity) -> Double {
        if activity.isGym { return EffortEstimate.gymReserve }
        if let effort = activity.effort, effort >= 1, effort.isFinite { return EffortEstimate.reserve(effort: effort) }
        let met = EffortEstimate.met(activeKcal: activity.activeKcal, weightKg: weight, minutes: activity.duration)
        return EffortEstimate.reserve(met: met ?? activity.kind.typicalMET, maxMET: maxMET)
    }

    /// A minute of everyday life without pulse. nil when nothing was recorded.
    func everydayReserve(_ minute: Int) -> Double? {
        guard grid.moving[minute] else { return nil }
        if let met = day.effort[minute] { return EffortEstimate.reserve(met: met, maxMET: maxMET) }
        guard let cadence = day.steps[minute], cadence > 0 else { return nil }
        return EffortEstimate.reserve(met: EffortEstimate.met(cadence: cadence), maxMET: maxMET)
    }

    func minutes(_ anchors: HeartAnchors) -> Minutes {
        var result = Minutes(points: Array(repeating: 0, count: clock.count), isEstimated: Array(repeating: false, count: clock.count))
        var sums = Array(repeating: 0.0, count: activities.count), counts = Array(repeating: 0, count: activities.count)
        var missing = Array(repeating: 0, count: activities.count)
        for minute in 0..<elapsed {
            let owner = grid.owner[minute]
            if let bpm = grid.heartRate[minute] {
                let reserve = anchors.reserve(bpm)
                guard grid.counts(minute, reserve: reserve) else { continue }
                let points = curve.pointsPerMinute(at: reserve)
                result.points[minute] = points
                if owner >= 0 {
                    sums[owner] += points
                    counts[owner] += 1
                }
            } else if owner >= 0 {
                missing[owner] += 1
                result.isEstimated[minute] = true
            } else if let reserve = everydayReserve(minute) {
                result.points[minute] = curve.pointsPerMinute(at: reserve)
                result.isEstimated[minute] = true
            }
        }
        // Enough pulse: the rest of the workout is like the measured part. Too little: estimate the gaps.
        let fill = activities.indices.map { index -> Double in
            guard missing[index] > 0 else { return 0 }
            let coverage = Double(counts[index]) / Double(counts[index] + missing[index])
            return coverage >= Self.scalableCoverage ? sums[index] / Double(counts[index])
                : curve.pointsPerMinute(at: assumedReserve(activities[index]))
        }
        for minute in 0..<elapsed {
            if result.isEstimated[minute], grid.owner[minute] >= 0 { result.points[minute] = fill[grid.owner[minute]] }
            if result.isEstimated[minute] { result.estimated += result.points[minute] } else { result.measured += result.points[minute] }
        }
        applyTotals(&result)
        return result
    }

    /// Everyday points from the day's steps or energy, when there is no pulse and no time of day. They replace the
    /// points of the minutes, they never add to them.
    func applyTotals(_ result: inout Minutes) {
        guard heartRateMinutes < Self.minutesForMinuteScoring, day.steps.isEmpty, day.effort.isEmpty else { return }
        let estimate: Double
        if let steps = total(.steps) {
            estimate = Self.pointsPerThousandSteps * steps / 1_000
        } else if let energy = total(.activeEnergy) {
            let workouts = activities.compactMap(\.activeKcal).filter { $0.isFinite && $0 > 0 }.reduce(0, +)
            estimate = Self.pointsPerKcalPerKg * max(energy - workouts, 0) / weight
        } else {
            return
        }
        let everyday = (0..<elapsed).filter { grid.owner[$0] < 0 }
        let fromMinutes = everyday.reduce(0) { $0 + result.points[$1] }
        guard estimate > fromMinutes else { return }
        for minute in everyday { result.points[minute] = 0 }
        result.measured -= fromMinutes
        result.fromTotals = estimate
        result.estimated += estimate
    }

    func total(_ metric: MetricID) -> Double? {
        guard let value = day.totals[metric], value > 0, value.isFinite else { return nil }
        // More than anybody ever did in a day; keeps broken imports from filling the whole score.
        return min(value, metric == .steps ? 150_000 : 15_000)
    }

    var heartRateMinutes: Int { grid.heartRate[..<elapsed].lazy.filter { $0 != nil }.count }

    // MARK: Muscles

    struct Muscles {
        var points: [Double]
        var source: [SetsSource?]
        /// (minute, points)
        var timeline: [(minute: Int, points: Double)] = []
        var sets: Double?
        var volume: Double?
    }

    func muscles() -> Muscles {
        var result = Muscles(points: Array(repeating: 0, count: activities.count), source: Array(repeating: nil, count: activities.count))
        var owners: [UUID: Int] = [:]
        for (index, activity) in activities.enumerated() where activity.ownsSets {
            if let session = activity.session { owners[session.id] = index }
        }
        var logged = 0.0, volume = 0.0, counted = 0.0
        var isIncomplete = false, hasLogged = false
        for set in log.sets(in: clock.interval) where set.date <= now {
            guard let index = owners[set.sessionID] else { continue }
            hasLogged = true
            result.points[index] += set.points
            result.source[index] = .logged
            result.timeline.append((clock.minute(of: set.date), set.points))
            if set.countsAsSet { logged += 1 }
            volume += set.volumeKg
        }
        for (index, activity) in activities.enumerated() where activity.kind.isStrength && activity.session?.sets.isEmpty != false {
            let own = (0..<elapsed).filter { grid.owner[$0] == index }
            // A second recording of the same hour owns few of its minutes; its sets are already counted.
            let present = activity.parts.reduce(0) { $0 + clock.minutes(in: $1).clamped(to: 0..<elapsed).count }
            guard !own.isEmpty, own.count * 2 >= present else { continue }
            let share = clock.share(own.count, of: activity.parts)
            let sets: Double
            if let count = activity.completedSets, count > 0 {
                sets = Double(min(count, 100)) * share
                counted += sets
                result.source[index] = .count
            } else {
                sets = min(Self.mostSetsFromDuration, Self.setsPerMinute * activity.duration) * share
                isIncomplete = true
                result.source[index] = .duration
            }
            let hardness = activity.effort.flatMap { $0 >= 1 && $0.isFinite ? SetHardness.value(rir: 10 - $0) : nil } ?? 1
            let points = StrengthLog.pointsPerHardSet * sets * hardness
            result.points[index] = points
            result.timeline += own.map { ($0, points / Double(own.count)) }
        }
        let isLogging = log.hasData(until: min(now, clock.interval.end))
        if hasLogged || counted > 0 || (isLogging && !isIncomplete) { result.sets = logged + counted }
        if hasLogged || (isLogging && !isIncomplete && counted == 0) { result.volume = volume }
        return result
    }

    /// Muscle points of workouts George doesn't know, by his table for other sports.
    func sportPoints() -> Double {
        activities.enumerated().reduce(0) { total, entry in
            let (index, activity) = entry
            guard activity.session == nil, !activity.kind.isStrength else { return total }
            guard let load = SportLoad.hardSets(activity.kind, minutes: activity.duration, effort: activity.effort) else { return total }
            let today = (0..<elapsed).reduce(0) { $0 + (grid.owner[$1] == index ? 1 : 0) }
            return total + StrengthLog.pointsPerHardSet * load * clock.share(today, of: activity.parts)
        }
    }

    // MARK: Result

    func result() -> StrainDay {
        let heartRateMinutes = heartRateMinutes
        let cardio = minutes(anchors)
        let muscles = muscles()
        let muscular = muscles.points.reduce(0, +)
        let points = cardio.total + muscular
        let strain = StrainEngine.strain(points: points)
        let end = min(now, clock.interval.end)
        let steps = day.steps.isEmpty ? total(.steps) ?? 0 : day.steps.values.reduce(0) { $0 + max($1 ?? 0, 0) }

        var zones = Array(repeating: 0.0, count: HeartZone.allCases.count)
        var parts = activities.enumerated().map { index, activity in
            StrainPart(workoutID: activity.id, kind: activity.kind, sessionID: activity.session?.id,
                       muscularPoints: muscles.points[index], setsSource: muscles.source[index])
        }
        var everyday = StrainPart(cardioPoints: cardio.fromTotals)
        var estimated = Array(repeating: 0.0, count: parts.count), everydayEstimated = cardio.fromTotals
        var covered = Array(repeating: 0, count: parts.count)
        var cardioMinutes = 0.0
        let cardioFloor = curve.pointsPerMinute(at: HeartZone.moderate.lowerBorder)
        for minute in 0..<elapsed {
            let owner = grid.owner[minute], value = cardio.points[minute]
            let zone = grid.heartRate[minute].map(anchors.zone)
            if owner >= 0 {
                parts[owner].cardioPoints += value
                parts[owner].minutes += 1
                if cardio.isEstimated[minute] { estimated[owner] += value }
                if let zone {
                    covered[owner] += 1
                    parts[owner].zoneMinutes[zone.rawValue] += 1
                    zones[zone.rawValue] += 1
                }
                if !activities[owner].isGym, value >= cardioFloor - HeartZone.tolerance { cardioMinutes += 1 }
            } else {
                everyday.cardioPoints += value
                if cardio.isEstimated[minute] { everydayEstimated += value }
                if let zone, zone > .veryLight, grid.counts(minute, reserve: anchors.reserve(grid.heartRate[minute] ?? 0)) {
                    everyday.zoneMinutes[zone.rawValue] += 1
                    zones[zone.rawValue] += 1
                }
            }
        }
        for index in parts.indices {
            if parts[index].minutes > 0 { parts[index].heartRateCoverage = Double(covered[index]) / parts[index].minutes }
            let unsure = estimated[index] + (parts[index].setsSource == .logged ? 0 : parts[index].muscularPoints)
            parts[index].isEstimated = unsure > 0.2 * parts[index].points
        }
        everyday.isEstimated = everydayEstimated > 0.2 * everyday.points
        let order = activities.indices.sorted {
            (activities[$0].parts.first?.start ?? .distantPast, $0) < (activities[$1].parts.first?.start ?? .distantPast, $1)
        }
        parts = order.map { parts[$0] }.filter { $0.minutes > 0 || $0.points > 0 } + [everyday]
        if points > 0 { for index in parts.indices { parts[index].share = strain * parts[index].points / points } }

        let hasAnything = heartRateMinutes > 0 || steps > 0 || !day.effort.isEmpty || total(.activeEnergy) != nil || parts.count > 1
        let strengthParts = activities.filter(\.isGym).flatMap(\.allParts)
        let isKnown = heartRateMinutes >= 240 || parts.count > 1 || steps >= 1_000
        return StrainDay(
            day: day.day,
            score: hasAnything ? score(strain, muscular: muscular, parts: parts, heartRateMinutes: heartRateMinutes)
                : .missing(.strain, .nothingRecorded, engine: StrainEngine.version),
            cardioPoints: cardio.total, muscularPoints: muscular, sportPoints: sportPoints(), parts: hasAnything ? parts : [],
            zoneMinutes: zones, curve: hasAnything ? strainCurve(cardio, muscles) : [], heartRateMinutes: heartRateMinutes,
            daytimeHeartRate: daytimeHeartRate(), workoutMinutes: clock.covered(by: activities.flatMap(\.allParts), until: end),
            strengthMinutes: clock.covered(by: strengthParts, until: end), cardioMinutes: cardioMinutes,
            hardSets: muscles.sets, liftedVolume: muscles.volume, isKnown: isKnown,
            isMuscularKnown: isKnown || log.hasData(until: end),
            isFinal: now >= clock.interval.end.addingTimeInterval(48 * 3_600), anchors: anchors)
    }

    func score(_ strain: Double, muscular: Double, parts: [StrainPart], heartRateMinutes: Int) -> ScoreResult {
        // The likely range: the max heart rate one sigma off, sets a quarter off, estimated minutes 30 % off.
        func bound(_ direction: Double, sets: Double, estimates: Double) -> Double {
            let shifted = minutes(anchors.shiftingMaximum(by: -direction * anchors.maximum.sigma))
            return StrainEngine.strain(points: shifted.measured + estimates * shifted.estimated + sets * muscular)
        }
        // Every driver is in strain points, so the rows add up to the score.
        var drivers = parts.map {
            ScoreDriver(id: $0.id, value: $0.share, effect: $0.share, weight: strain > 0 ? $0.share / strain : 0)
        }.sorted { $0.effect > $1.effect }
        if heartRateMinutes == 0 { drivers.append(ScoreDriver(id: StrainEngine.heartRateID, isAvailable: false)) }
        let state: ScoreState = now < clock.interval.end ? .provisional
            : heartRateMinutes == 0 ? .partial(missing: [StrainEngine.heartRateID]) : .ready
        return ScoreResult(kind: .strain, value: strain, low: min(bound(-1, sets: 0.75, estimates: 0.7), strain),
                           high: max(bound(1, sets: 1.25, estimates: 1.3), strain), state: state, drivers: drivers,
                           confidence: confidence(parts: parts, heartRateMinutes: heartRateMinutes), engine: StrainEngine.version)
    }

    /// High when workouts and waking hours are covered, two weeks of resting heart rate exist and the max heart rate comes
    /// from a test or a hard workout. One miss makes it medium, two make it low.
    func confidence(parts: [StrainPart], heartRateMinutes: Int) -> Confidence {
        guard heartRateMinutes > 0, anchors.isPlausible, anchors.restingDays > 0,
              anchors.maximum.isAgeKnown || anchors.maximum.source == .manual else { return .low }
        let workouts = parts.filter { !$0.isEveryday }
        let workoutMinutes = workouts.reduce(0) { $0 + $1.minutes }
        let covered = workouts.reduce(0) { $0 + $1.minutes * ($1.heartRateCoverage ?? 0) }
        let awake = awakeMinutes()
        let awakeCovered = awake.lazy.filter { grid.heartRate[$0] != nil }.count
        let misses = [
            workoutMinutes > 0 && covered < 0.8 * workoutMinutes,
            Double(awakeCovered) < 0.6 * Double(awake.count),
            anchors.restingDays < 14,
            anchors.maximum.source != .manual && anchors.maximum.allOutPeaks < 1,
        ].filter { $0 }.count
        if misses > 1 { return .low }
        let countedSets = parts.contains { $0.setsSource == .count || $0.setsSource == .duration }
        return misses == 1 || countedSets ? .medium : .high
    }

    /// Minutes that are over and not asleep. Without any sleep record 07:00–23:00.
    func awakeMinutes() -> [Int] {
        var asleep = Array(repeating: false, count: clock.count)
        var hasSleep = false
        for segment in (previous?.sleep ?? []) + day.sleep where segment.stage != .inBed && segment.stage != .awake && segment.end > segment.start {
            for minute in clock.minutes(in: DateInterval(start: segment.start, end: segment.end)) {
                asleep[minute] = true
                hasSleep = true
            }
        }
        return (0..<elapsed).filter { hasSleep ? !asleep[$0] : Self.assumedAwake.contains($0) }
    }

    /// Workouts are left out, otherwise every training day would look worse than a day on the sofa.
    func daytimeHeartRate() -> Double? {
        let values = awakeMinutes().compactMap { grid.owner[$0] < 0 ? grid.heartRate[$0] : nil }
        return values.count >= Self.minutesForDaytimeAverage ? Stats.mean(values) : nil
    }

    func strainCurve(_ cardio: Minutes, _ muscles: Muscles) -> [Double] {
        var points = cardio.points
        for entry in muscles.timeline where elapsed > 0 { points[min(entry.minute, elapsed - 1)] += entry.points }
        if cardio.fromTotals > 0 {
            let awake = Self.assumedAwake.clamped(to: 0..<elapsed)
            let minutes = awake.isEmpty ? 0..<elapsed : awake
            for minute in minutes { points[minute] += cardio.fromTotals / Double(minutes.count) }
        }
        var sum = 0.0
        var result: [Double] = []
        for minute in 0..<elapsed {
            sum += points[minute]
            if (minute + 1) % StrainEngine.curveStep == 0 || minute == elapsed - 1 { result.append(StrainEngine.strain(points: sum)) }
        }
        return result
    }
}
