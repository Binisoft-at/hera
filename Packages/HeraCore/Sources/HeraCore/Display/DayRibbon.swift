import Foundation
import HeraBase
import HeraLoad
import HeraReadiness
import HeraSleep

/// One line through a day, cut into what happened: the night, a nap, a workout, a meditation, a walk, a tense stretch, and the ordinary
/// time between them. Everything a chart shows is worked out here; the view only draws.
public struct DayRibbon: Equatable, Sendable {
    public enum Topic: String, Sendable { case energy, stress, strain, heart, caffeine }

    public struct Point: Equatable, Sendable {
        public var date: Date
        public var value: Double
        /// Nothing was measured there; drawn paler.
        public var isEstimated: Bool

        public init(date: Date, value: Double, isEstimated: Bool = false) {
            self.date = date
            self.value = value
            self.isEstimated = isEstimated
        }
    }

    public struct Phase: Equatable, Identifiable, Sendable {
        /// In the order of who wins when two happen at the same time.
        public enum Kind: String, CaseIterable, Sendable { case sleep, nap, workout, mindful, active, tense }

        public var id: String
        public var kind: Kind
        /// The real times, for texts.
        public var start: Date
        public var end: Date
        /// The quarter hours it is drawn between. The numbers at both ends are the ones the finger reads there.
        public var from: Date
        public var to: Date
        /// What it did to the value, in points. nil when that can't be said.
        public var change: Double?
        /// Mean of the line during the phase. For Stress and heart rate.
        public var average: Double?
        public var workout: UUID?
        public var activity: ActivityKind?
        /// Its own name, for a workout.
        public var name: String?
        /// What was slept of a night or a nap, without the time awake. The sleep page says the same number.
        public var asleepMinutes: Double?
        /// Tonight's plan, not something that happened.
        public var isPlanned = false
    }

    /// A stretch of the line drawn in one go. Between two pieces is a gap.
    public struct Piece: Equatable, Identifiable, Sendable {
        public var id: Int
        public var points: [Point]
        public var phase: Phase?
        public var isForecast = false
    }

    /// Something short on the line, for example a coffee.
    public struct Mark: Equatable, Identifiable, Sendable {
        public var id: String
        public var metric: MetricID
        public var date: Date
        public var amount: Double
    }

    public struct Reading: Equatable, Sendable {
        public var point: Point
        public var phase: Phase?
        public var isForecast: Bool
    }

    public var topic: Topic
    public var timeZone: TimeZone
    public var domain: ClosedRange<Date>
    /// Lines of the grid from the bottom to the top, always three.
    public var lines: [Double]
    public var pieces: [Piece]
    /// By time, without overlaps.
    public var phases: [Phase]
    public var marks: [Mark]
    /// The latest value of a day that is still running.
    public var now: Point?
    public var lowest: Point?
    public var highest: Point?
    public var average: Double?
    /// What the forecast says for bedtime.
    public var atBedtime: Point?

    public var isEmpty: Bool { !pieces.contains { !$0.isForecast && !$0.points.isEmpty } }
    public var scale: ClosedRange<Double> { (lines.first ?? 0)...max(lines.last ?? 1, (lines.first ?? 0) + 1) }
}

// MARK: - What a finger reads

public extension DayRibbon {
    /// The clock at a point of the line. Stress and heart rate have theirs in the middle of the minutes it stands for, people read the beginning.
    func time(of point: Point) -> ClockTime {
        let back = topic == .stress ? Self.quarter / 2 : topic == .heart ? 150 : 0
        return ClockTime(point.date.addingTimeInterval(-back), timeZone: timeZone)
    }

    /// The nearest point of the line, never across a gap of more than half an hour. At the seam of two pieces the phase counts.
    func reading(at date: Date) -> Reading? {
        var best: (distance: TimeInterval, reading: Reading)?
        for piece in pieces {
            for point in piece.points {
                let distance = abs(point.date.timeIntervalSince(date))
                if let best, best.distance < distance || (best.distance == distance && piece.phase == nil) { continue }
                best = (distance, Reading(point: point, phase: piece.phase, isForecast: piece.isForecast))
            }
        }
        // Stress has no number while the body moves. There only `phase(at:)` answers.
        guard let best, best.distance <= 1_800, topic != .stress || best.distance <= 900 else { return nil }
        return best.reading
    }

    /// The phase at a moment, also where the line has a gap.
    func phase(at date: Date) -> Phase? { phases.first { $0.from <= date && date < $0.to } }
}

// MARK: - The four topics

public extension DayRibbon {
    static func energy(_ record: DayRecord, mindful: [DateInterval]? = nil, forecast: EnergyForecast? = nil) -> DayRibbon {
        let mindful = mindful ?? record.mindful ?? []
        let points = record.energy.curve.map { Point(date: $0.date, value: $0.value, isEstimated: $0.isEstimated) }
        let window = record.stress.window, isRunning = window.isRunning
        var phases = Self.phases(record, mindful: mindful, tense: true, grid: points.map(\.date))
        var credit = 0.0
        for index in phases.indices {
            if phases[index].kind == .mindful {
                // The small credit of the engine: the walk of the curve would mostly show the ordinary time around ten quiet minutes.
                let whole = DateInterval(start: phases[index].start, end: phases[index].end)
                let minutes = mindful.compactMap { $0.intersection(with: whole) }.coveredMinutes
                let more = min(ReadinessConstants.Energy.perMindfulMinute * minutes, ReadinessConstants.Energy.maximumMindful - credit)
                credit += max(0, more)
                phases[index].change = more > 0 ? more : nil
            } else {
                phases[index].change = change(points, phases[index])
            }
        }
        var ribbon = DayRibbon(.energy, record, points: points, phases: phases, lines: [0, 50, 100], end: isRunning ? nil : window.end)
        if isRunning, let forecast, let last = points.last {
            let ahead = [last] + forecast.curve.filter { $0.date > last.date }.map { Point(date: $0.date, value: $0.value, isEstimated: true) }
            if ahead.count > 1 {
                ribbon.pieces.append(Piece(id: ribbon.pieces.count, points: ahead, isForecast: true))
                ribbon.atBedtime = ahead.last
                ribbon.planSleep(from: ahead[ahead.count - 1].date)
            }
        }
        ribbon.marks = Self.coffee(record, in: ribbon.domain)
        return ribbon
    }

    static func stress(_ record: DayRecord, mindful: [DateInterval]? = nil, bedtime: Date? = nil) -> DayRibbon {
        let mindful = mindful ?? record.mindful ?? []
        let stress = record.stress, line = stress.line
        let half = quarter / 2
        let grid = stress.bins.map(\.start) + (stress.bins.last.map { [$0.end] } ?? [])
        var phases = Self.phases(record, mindful: mindful, tense: false, grid: grid)
        let points: [Point?] = zip(stress.bins, line).map { bin, value in value.map { Point(date: bin.start.addingTimeInterval(half), value: $0) } }
        for index in phases.indices {
            let phase = phases[index]
            let values = points.compactMap { $0 }.filter { phase.from <= $0.date && $0.date < phase.to }.map(\.value)
            phases[index].average = Stats.mean(values)
            if phase.kind == .mindful {
                phases[index].change = stress.mindfulEffects.first { $0.start < phase.end && $0.end > phase.start }?.change
            }
        }
        let top = Self.top(points.compactMap { $0?.value }.max())
        var ribbon = DayRibbon(.stress, record, points: points, phases: phases, lines: [0, top / 2, top], end: stress.window.isRunning ? nil : stress.window.end)
        ribbon.lowest = stress.lowest.map { Point(date: $0.date.addingTimeInterval(half), value: $0.value) }
        ribbon.highest = stress.highest.map { Point(date: $0.date.addingTimeInterval(half), value: $0.value) }
        ribbon.average = stress.score.value
        if stress.window.isRunning, let bedtime { ribbon.planSleep(from: bedtime) }
        ribbon.marks = Self.coffee(record, in: ribbon.domain)
        return ribbon
    }

    /// The calendar day, because Strain counts from midnight.
    static func strain(_ record: DayRecord, mindful: [DateInterval]? = nil, isToday: Bool) -> DayRibbon {
        let mindful = mindful ?? record.mindful ?? []
        let start = record.day.start(in: record.timeZone), end = record.day.end(in: record.timeZone)
        let points: [Point] = [Point(date: start, value: 0)] + record.strain.curve.enumerated().map {
            Point(date: min(end, start.addingTimeInterval(Double($0.offset + 1) * quarter)), value: $0.element)
        }
        var phases = Self.phases(record, mindful: mindful, tense: false, grid: points.map(\.date))
        // Asleep, Strain stands still. "+0" would say nothing.
        for index in phases.indices { phases[index].change = change(points, phases[index]).flatMap { $0 >= 0.5 ? $0 : nil } }
        let top = Self.top(max(points.last?.value ?? 0, record.target.isPaused ? 0 : record.target.high))
        var ribbon = DayRibbon(.strain, record, points: points, phases: phases, lines: [0, top / 2, top], end: end, isRunning: isToday)
        // A line that only rises has no low and no high worth a mark.
        (ribbon.lowest, ribbon.highest) = (nil, nil)
        return ribbon
    }

    /// Heart rate in steps of five minutes. Only where the minutes are at hand: they stay on the iPhone.
    static func heart(_ record: DayRecord, health: HealthDay, isToday: Bool) -> DayRibbon {
        let step = 5, start = health.start, end = record.day.end(in: record.timeZone)
        var points: [Point?] = []
        for first in stride(from: 0, to: health.minuteCount, by: step) {
            let values = (first..<min(first + step, health.minuteCount)).compactMap { health.heartRate[$0] }
            points.append(values.count >= 1 ? Point(date: start.addingTimeInterval((Double(first) + 2.5) * 60), value: Stats.median(values) ?? values[0]) : nil)
        }
        let grid = (0...max(1, health.minuteCount / step)).map { start.addingTimeInterval(Double($0 * step) * 60) }
        var phases = Self.phases(record, mindful: health.mindful, tense: false, grid: grid)
        let known = points.compactMap { $0 }
        for index in phases.indices {
            let values = known.filter { phases[index].from <= $0.date && $0.date < phases[index].to }.map(\.value)
            phases[index].average = Stats.mean(values)
        }
        let low = 10 * ((known.map(\.value).min() ?? 50) / 10).rounded(.down)
        // A little room at the top: a line along the edge of the chart would be half a line.
        let span = 20 * max(2, (((known.map(\.value).max() ?? 100) + 3 - low) / 20).rounded(.up))
        var ribbon = DayRibbon(.heart, record, points: points, phases: phases, lines: [low, low + span / 2, low + span], end: end, isRunning: isToday, reach: 4)
        ribbon.lowest = known.min { $0.value < $1.value }
        ribbon.highest = known.max { $0.value < $1.value }
        ribbon.average = Stats.mean(known.map(\.value))
        return ribbon
    }

    /// What is left of the day's cups. Only sleep is marked: it is the one thing the curve matters for.
    static func caffeine(_ record: DayRecord, curve: [TimedSample], now: Date?) -> DayRibbon {
        let all = curve.map { Point(date: $0.start, value: $0.value) }
        let points = all.filter { point in now.map { point.date <= $0 } ?? true }
        let phases = Self.phases(record, mindful: [], tense: false, grid: all.map(\.date)).filter { $0.kind == .sleep || $0.kind == .nap }
        let top = max(60, 30 * (((all.map(\.value).max() ?? 0) * 1.05) / 30).rounded(.up))
        var ribbon = DayRibbon(.caffeine, record, points: points, phases: phases, lines: [0, top / 2, top], end: record.day.end(in: record.timeZone), isRunning: now != nil)
        (ribbon.lowest, ribbon.highest) = (nil, nil)
        let ahead = points.suffix(1) + all.dropFirst(points.count)
        if ahead.count > 1 { ribbon.pieces.append(Piece(id: ribbon.pieces.count, points: Array(ahead), isForecast: true)) }
        ribbon.marks = coffee(record, in: ribbon.domain)
        return ribbon
    }
}

// MARK: - Putting it together

extension DayRibbon {
    /// Stress, Energy and Strain all go in the same steps.
    static let quarter = Double(ReadinessConstants.Stress.binMinutes) * 60

    /// - Parameters:
    ///   - points: one entry per step, nil where nothing was measured.
    ///   - end: last moment of the axis; nil = 24 hours after its start.
    ///   - reach: missing steps the line crosses without a gap.
    init(_ topic: Topic, _ record: DayRecord, points: [Point?], phases: [Phase], lines: [Double], end: Date?, isRunning: Bool? = nil, reach: Int = 0) {
        let known = points.compactMap { $0 }, window = record.stress.window
        let isRunning = isRunning ?? window.isRunning
        let first = topic == .energy || topic == .stress ? window.start : record.day.start(in: record.timeZone)
        self.topic = topic
        timeZone = record.timeZone
        self.lines = lines
        self.phases = phases
        marks = []
        domain = first...max(end ?? first.addingTimeInterval(86_400), known.last?.date ?? first, first.addingTimeInterval(3_600))
        now = isRunning ? known.last : nil
        lowest = known.min { $0.value < $1.value }
        highest = known.max { $0.value < $1.value }
        average = nil
        pieces = Self.pieces(points, phases: phases, reach: reach, sharesEdges: topic == .energy || topic == .strain || topic == .caffeine)
    }

    /// Cuts the line at every phase and at every gap. A curve that has its points at the edges of the quarter hours (Energy, Strain) shares
    /// the point at a cut; one with a value per quarter hour (Stress) doesn't.
    static func pieces(_ points: [Point?], phases: [Phase], reach: Int, sharesEdges: Bool) -> [Piece] {
        var result: [Piece] = []
        var current: [Point] = [], phase: Phase?, missing = 0
        func close() {
            if current.count > (sharesEdges ? 1 : 0) { result.append(Piece(id: result.count, points: current, phase: phase)) }
            current = []
        }
        for (index, point) in points.enumerated() {
            guard let point else {
                missing += 1
                if missing > reach { close() }
                continue
            }
            defer { missing = 0 }
            // With shared edges the stretch that ends at this point decides, otherwise the moment of the point itself.
            let moment = sharesEdges ? (index + 1 < points.count ? point.date : point.date.addingTimeInterval(-1)) : point.date
            let next = phases.first { $0.from <= moment && moment < $0.to }
            if next?.id != phase?.id {
                if sharesEdges, !current.isEmpty { current.append(point) }
                close()
                phase = next
            }
            current.append(point)
        }
        close()
        return result
    }

    static func change(_ points: [Point], _ phase: Phase) -> Double? {
        guard let first = points.first(where: { $0.date >= phase.from }), let last = points.last(where: { $0.date <= phase.to }), last.date > first.date else { return nil }
        return last.value - first.value
    }

    /// 60, 80 or 100: a quiet day uses the height, and two days still look alike.
    static func top(_ highest: Double?) -> Double { Stats.clamp((((highest ?? 0) + 5) / 20).rounded(.up) * 20, 60, 100) }

    static func coffee(_ record: DayRecord, in domain: ClosedRange<Date>) -> [Mark] {
        record.caffeineDoses.enumerated().filter { $0.element.value > 0 && domain.contains($0.element.start) }
            .map { Mark(id: "caffeine-\($0.offset)", metric: .caffeine, date: $0.element.start, amount: $0.element.value) }
    }

    /// The bed at the right end of today: three quarters of an hour are enough for its symbol.
    mutating func planSleep(from bedtime: Date) {
        let end = bedtime.addingTimeInterval(2_700)
        guard bedtime > domain.lowerBound, now.map({ $0.date <= bedtime }) ?? true else { return }
        domain = domain.lowerBound...end
        phases.append(Phase(id: "planned", kind: .sleep, start: bedtime, end: end, from: bedtime, to: end, isPlanned: true))
    }

    /// - Parameter grid: the moments the line can be cut at, evenly spaced.
    static func phases(_ record: DayRecord, mindful: [DateInterval], tense: Bool, grid: [Date]) -> [Phase] {
        guard grid.count > 1, let first = grid.first else { return [] }
        let step = grid[1].timeIntervalSince(first), count = grid.count - 1
        var found: [Phase] = []
        func add(_ id: String, _ kind: Phase.Kind, _ start: Date, _ end: Date, _ more: (inout Phase) -> Void = { _ in }) {
            var phase = Phase(id: id, kind: kind, start: start, end: end, from: start, to: end)
            more(&phase)
            found.append(phase)
        }
        if let night = record.night {
            add("sleep", .sleep, night.fellAsleep, night.wokeUp) { $0.asleepMinutes = night.asleepMinutes }
        } else {
            // A night that goes on, or one too short for a score: the line rises all the same, and it says why.
            for run in runs(record.stress.bins, atLeast: 2, where: { $0.kind == .asleep }) { add("sleep-\(Int(run.start.timeIntervalSince1970))", .sleep, run.start, run.end) }
        }
        for nap in record.naps { add("nap-\(Int(nap.start.timeIntervalSince1970))", .nap, nap.start, nap.end) { $0.asleepMinutes = nap.asleepMinutes } }
        // On the calendar day of Strain the late ones begin after the last step and fall out by themselves.
        for workout in record.workouts + (record.lateWorkouts ?? []) where workout.end.timeIntervalSince(workout.start) >= 300 {
            add("workout-\(workout.id.uuidString)", .workout, workout.start, workout.end) {
                $0.workout = workout.id
                $0.activity = workout.kind
                $0.name = workout.title ?? workout.kind.title
            }
        }
        for part in DayTimeline.joined(mindful) where part.duration >= 60 { add("mindful-\(Int(part.start.timeIntervalSince1970))", .mindful, part.start, part.end) }
        for run in runs(record.stress.bins, atLeast: 2, where: { $0.kind == .activity }) { add("active-\(Int(run.start.timeIntervalSince1970))", .active, run.start, run.end) }
        if tense {
            for run in runs(record.stress.bins, atLeast: 2, where: { $0.kind == .still && $0.value.map { LevelBand($0) == .high } ?? false }) {
                add("tense-\(Int(run.start.timeIntervalSince1970))", .tense, run.start, run.end)
            }
        }
        // Every step of the grid belongs to one phase at most. A phase takes the steps it fills at least half, or the one it fills most.
        var owner = [Int?](repeating: nil, count: count)
        let order = found.indices.sorted { (rank(found[$0].kind), found[$0].start) < (rank(found[$1].kind), found[$1].start) }
        for index in order {
            let start = found[index].start.timeIntervalSince(first) / step, end = found[index].end.timeIntervalSince(first) / step
            let low = max(0, Int(start.rounded(.down))), high = min(count, Int(end.rounded(.up)))
            guard low < high else { continue }
            func share(_ slot: Int) -> Double { min(end, Double(slot + 1)) - max(start, Double(slot)) }
            var slots = (low..<high).filter { owner[$0] == nil && share($0) >= 0.5 }
            if slots.isEmpty, let best = (low..<high).filter({ owner[$0] == nil }).max(by: { share($0) < share($1) }) { slots = [best] }
            for slot in slots { owner[slot] = index }
        }
        return found.indices.compactMap { index -> Phase? in
            // Cut in two by something more important, the longer part stays.
            var best = 0..<0, slot = 0
            while slot < count {
                guard owner[slot] == index else { slot += 1; continue }
                let begin = slot
                while slot < count, owner[slot] == index { slot += 1 }
                if slot - begin > best.count { best = begin..<slot }
            }
            let isRun = found[index].kind == .active || found[index].kind == .tense
            // Right after a workout the body only calms down: that is no walk of its own before it lasts three quarters of an hour.
            let isCooldown = found[index].kind == .active && best.lowerBound > 0 && owner[max(0, best.lowerBound - 1)].map { found[$0].kind == .workout } ?? false
            guard Double(best.count) * step >= (isRun ? isCooldown ? 2_700 : 1_800 : 1) else { return nil }
            var phase = found[index]
            phase.from = grid[best.lowerBound]
            phase.to = grid[best.upperBound]
            if isRun { (phase.start, phase.end) = (phase.from, phase.to) }
            return phase
        }.sorted { $0.from < $1.from }
    }

    private static func rank(_ kind: Phase.Kind) -> Int { Phase.Kind.allCases.firstIndex(of: kind) ?? 0 }

    private static func runs(_ bins: [StressBin], atLeast least: Int, where test: (StressBin) -> Bool) -> [DateInterval] {
        var result: [DateInterval] = [], index = 0
        while index < bins.count {
            guard test(bins[index]) else { index += 1; continue }
            let begin = index
            while index < bins.count, test(bins[index]) { index += 1 }
            if index - begin >= least { result.append(DateInterval(start: bins[begin].start, end: bins[index - 1].end)) }
        }
        return result
    }
}

public extension DayRibbon {
    /// The energy line from what the watch and the widgets have. Without phases (an older iPhone) it is one line.
    init(snapshot: HeraSnapshot, now: Date) {
        let points = snapshot.energy.filter { !$0.isForecast }.map { Point(date: $0.date, value: $0.value) }
        let phases = (snapshot.phases ?? []).compactMap { phase in
            Phase.Kind(rawValue: phase.kind).map {
                Phase(id: "\(phase.kind)-\(Int(phase.from.timeIntervalSince1970))", kind: $0, start: phase.from, end: phase.to, from: phase.from, to: phase.to,
                      isPlanned: $0 == .sleep && phase.from > (points.last?.date ?? now))
            }
        }
        let first = points.first?.date ?? now, isRunning = snapshot.isCurrent(at: now) && !points.isEmpty
        var pieces = Self.pieces(points, phases: phases, reach: 0, sharesEdges: true)
        let ahead = points.suffix(1) + snapshot.energy.filter { $0.isForecast && $0.date > (points.last?.date ?? first) }.map { Point(date: $0.date, value: $0.value, isEstimated: true) }
        if ahead.count > 1 { pieces.append(Piece(id: pieces.count, points: Array(ahead), isForecast: true)) }
        let end = [ahead.count > 1 || !isRunning ? ahead.last?.date : first.addingTimeInterval(86_400), phases.last?.to].compactMap { $0 }.max() ?? first
        self.init(topic: .energy, timeZone: .current, domain: first...max(end, first.addingTimeInterval(3_600)), lines: [0, 50, 100], pieces: pieces, phases: phases, marks: [])
        self.now = isRunning ? snapshot.energyNow(at: now).map { Point(date: min(max(now, first), domain.upperBound), value: $0) } : nil
        lowest = points.min { $0.value < $1.value }
        highest = points.max { $0.value < $1.value }
        atBedtime = ahead.count > 1 ? ahead.last : nil
    }
}

/// Where the pieces of a line end, so that a gap of the same width stands between any two of them.
public enum RibbonSeam {
    public struct Piece: Equatable, Sendable {
        /// Its real ends, in points.
        public var from: Double
        public var to: Double
        public var isPhase: Bool

        public init(from: Double, to: Double, isPhase: Bool) {
            self.from = from
            self.to = to
            self.isPhase = isPhase
        }
    }

    /// The ends to draw between; nil for an ordinary stretch too short to be seen. What happened keeps its full length and the ordinary time
    /// makes room; between two phases the longer one does.
    /// - Parameter gap: distance between the ends of two lines, with their round caps: a little air + the width of the line.
    public static func trim(_ pieces: [Piece], gap: Double, least: Double = 4) -> [ClosedRange<Double>?] {
        var ends = pieces.map { ($0.from, max($0.from, $0.to)) }
        for index in pieces.indices.dropFirst() {
            let missing = gap - (pieces[index].from - pieces[index - 1].to)
            guard missing > 0 else { continue }
            let before = pieces[index - 1], after = pieces[index]
            let takesBefore = before.isPhase == after.isPhase ? before.to - before.from >= after.to - after.from : !before.isPhase
            if takesBefore { ends[index - 1].1 -= missing } else { ends[index].0 += missing }
        }
        return pieces.indices.map { index in
            let (low, high) = ends[index], piece = pieces[index]
            if high - low >= least { return low...high }
            // A single value is a dot. An ordinary one that touches a neighbour gives way.
            if piece.to == piece.from { return piece.isPhase || (low, high) == (piece.from, piece.to) ? piece.from...piece.to : nil }
            guard piece.isPhase else { return nil }
            // A meditation of ten minutes is a short stroke, never nothing.
            let middle = (piece.from + piece.to) / 2
            return (middle - least / 2)...(middle + least / 2)
        }
    }
}

/// The symbols above a chart: each over its phase, moved a little when two would touch, left out when there is no room.
public enum RibbonLane {
    public struct Item: Equatable, Sendable {
        /// Where its phase starts and how wide that is, in points.
        public var start: Double
        public var width: Double
        /// Higher stays longer when there isn't room for all.
        public var weight: Int

        public init(start: Double, width: Double, weight: Int) {
            self.start = start
            self.width = width
            self.weight = weight
        }
    }

    /// Left and right edge per item in the order given, nil for one that has no room. Items must be sorted by `start`.
    /// - Parameter drift: how far a symbol may stand beside the middle of its phase. Further away nobody would connect the two.
    public static func place(_ items: [Item], in width: Double, minimum: Double, gap: Double = 3, drift: Double = 10) -> [ClosedRange<Double>?] {
        func size(_ index: Int) -> Double { min(width, max(minimum, items[index].width)) }
        /// The left edges when just these stand there, each as near to the middle of its phase as the others allow. nil when one of them
        /// would have to move too far, however they are arranged.
        func edges(_ kept: [Int]) -> [Double]? {
            let wanted = kept.map { min(max(0, items[$0].start + items[$0].width / 2 - size($0) / 2), width - size($0)) }
            // Where each would stand with everything pushed to the left. From there none may move less than the one before it.
            var packed: [Double] = [], taken = 0.0
            for index in kept {
                packed.append(taken)
                taken += size(index) + gap
            }
            let room = width - (taken - gap)
            guard room >= -0.01 else { return nil }
            // Symbols that touch move together, and the two that are furthest off share the way, so it is as short as it can be.
            var groups: [(low: Double, high: Double, count: Int)] = []
            func middle(_ index: Int) -> Double { (groups[index].low + groups[index].high) / 2 }
            for (want, start) in zip(wanted, packed) {
                groups.append((want - start, want - start, 1))
                while groups.count > 1, middle(groups.count - 2) > middle(groups.count - 1) {
                    let last = groups.removeLast(), other = groups.removeLast()
                    groups.append((min(other.low, last.low), max(other.high, last.high), other.count + last.count))
                }
            }
            let moved = groups.indices.flatMap { Array(repeating: min(max(0, middle($0)), max(0, room)), count: groups[$0].count) }
            let left = zip(packed, moved).map { $0 + $1 }
            return zip(left, wanted).allSatisfy { abs($0 - $1) <= drift + 0.01 } ? left : nil
        }
        // The most important ones choose first. The others get what is left, so a free place never stays empty.
        var kept: [Int] = [], left: [Double] = []
        for index in items.indices.sorted(by: { (items[$0].weight, items[$0].width, $1) > (items[$1].weight, items[$1].width, $0) }) {
            let more = (kept + [index]).sorted()
            if let found = edges(more) { (kept, left) = (more, found) }
        }
        var result = [ClosedRange<Double>?](repeating: nil, count: items.count)
        for (place, index) in kept.enumerated() { result[index] = left[place]...(left[place] + size(index)) }
        return result
    }
}

public extension DayRibbon.Phase {
    /// Who keeps the place above the chart when it gets crowded.
    var weight: Int {
        if isPlanned { return 3 }
        return switch kind {
        case .sleep: 6
        case .workout: 5
        case .nap, .mindful: 4
        case .tense: 2
        case .active: 1
        }
    }
}
