import Foundation
import Testing
@testable import HeraCore

@Suite("Day ribbon")
struct DayRibbonTests {
    static let zone = DayRunTests.zone, today = DayRunTests.today
    static func at(_ hour: Int, _ minute: Int, _ day: DayKey = today) -> Date { ClockTime(minutes: hour * 60 + minute).date(on: day, timeZone: zone) }

    static let demo = DemoDay(day: today, timeZone: zone)
    static let record = demo.record
    static let energy = DayRibbon.energy(record, forecast: demo.forecast)
    static let stress = DayRibbon.stress(record, bedtime: demo.bedtime)

    @Test func piecesFollowThePhases() {
        for ribbon in [Self.energy, Self.stress] {
            for (a, b) in zip(ribbon.phases, ribbon.phases.dropFirst()) { #expect(a.to <= b.from) }
            for piece in ribbon.pieces where !piece.isForecast {
                guard let phase = piece.phase else {
                    let middle = piece.points[piece.points.count / 2].date
                    #expect(!ribbon.phases.contains { $0.from < middle && middle < $0.to })
                    continue
                }
                #expect(piece.points.allSatisfy { phase.from <= $0.date && $0.date <= phase.to })
            }
        }
    }

    /// No quarter hour gets lost: the pieces put together are the curve of the engine.
    @Test func energyKeepsEveryPoint() {
        var dates: [Date] = []
        for piece in Self.energy.pieces where !piece.isForecast { for point in piece.points where dates.last != point.date { dates.append(point.date) } }
        #expect(dates == Self.record.energy.curve.map(\.date))
    }

    @Test func eachPhaseSaysWhatItDid() throws {
        func phase(_ kind: DayRibbon.Phase.Kind) throws -> DayRibbon.Phase { try #require(Self.energy.phases.first { $0.kind == kind }) }
        #expect(try #require(phase(.sleep).change) > 40)
        #expect(try #require(phase(.nap).change) > 2)
        #expect(try #require(phase(.workout).change) < -10)
        #expect(try #require(phase(.active).change) < 0)
        #expect(abs(try #require(phase(.mindful).change) - 1.2) < 1e-9)
        // The number of a phase is the walk of the line between its two ends.
        let workout = try phase(.workout), curve = Self.record.energy.curve
        let walk = try #require(curve.first { $0.date == workout.to }).value - (try #require(curve.first { $0.date == workout.from })).value
        #expect(abs(try #require(workout.change) - walk) < 1e-9)
        #expect(Self.energy.phases.last?.isPlanned == true)
        #expect(Self.energy.atBedtime?.date == Self.at(22, 45))
    }

    /// Stress and Energy go on until the night begins, and a run at a quarter past midnight is no nameless tension there.
    @Test func trainingAfterMidnightIsInTheDayItEnds() throws {
        let day = Self.today - 1, bed = Self.at(1, 30)
        var days = DayRunTests.demo.days
        for index in days.indices where days[index].day >= day {
            days[index].sleep = days[index].sleep.filter { $0.end > bed || $0.start < Self.at(18, 0, day) }.map { sample in
                var sample = sample
                if sample.start >= Self.at(18, 0, day) { sample.start = max(sample.start, bed) }
                return sample
            }
            if days[index].day == Self.today { days[index].workouts.append(WorkoutRecord(id: UUID(), kind: .running, start: Self.at(0, 15), end: Self.at(1, 0))) }
        }
        let records = DayRunTests.records(days, day...Self.today, context: DayRunTests.context), evening = try #require(records[day]), next = try #require(records[Self.today])
        let run = try #require(evening.lateWorkouts?.first)
        #expect(evening.lateWorkouts?.count == 1 && next.workouts.contains { $0.id == run.id } && !evening.workouts.contains { $0.id == run.id } && next.lateWorkouts == nil)
        for ribbon in [DayRibbon.energy(evening), DayRibbon.stress(evening)] { #expect(ribbon.phases.contains { $0.workout == run.id }) }
        #expect(!DayRibbon.strain(evening, isToday: false).phases.contains { $0.workout == run.id })
        #expect(DayRibbon.strain(next, isToday: true).phases.contains { $0.workout == run.id })
    }

    /// Stress has no number while the body moves: a real gap, and the phase still answers.
    @Test func movementIsAGapInStress() throws {
        let workout = try #require(Self.stress.phases.first { $0.kind == .workout })
        #expect(!Self.stress.pieces.contains { $0.phase?.id == workout.id })
        #expect(Self.stress.phase(at: workout.from.addingTimeInterval(60)) == workout)
    }

    @Test func theFingerReadsThePoint() throws {
        let workout = try #require(Self.energy.phases.first { $0.kind == .workout })
        let reading = try #require(Self.energy.reading(at: workout.from.addingTimeInterval(1_900)))
        #expect(reading.phase == workout && !reading.isForecast)
        #expect(try #require(Self.energy.reading(at: Self.at(20, 0))).isForecast)
        #expect(Self.energy.reading(at: Self.energy.domain.upperBound.addingTimeInterval(7_200)) == nil)
    }

    @Test func theLongerPartStaysWhenAWorkoutCutsAWalk() {
        let grid = (0...16).map { Self.at(8, 0).addingTimeInterval(Double($0) * 900) }
        var record = Self.record
        record.night = nil
        record.naps = []
        record.mindful = nil
        record.stress.bins = grid.dropLast().map { StressBin(start: $0, kind: .activity) }
        record.workouts = [WorkoutRecord(kind: .running, start: Self.at(8, 46), end: Self.at(9, 31))]
        let phases = DayRibbon.phases(record, mindful: [DateInterval(start: Self.at(9, 0), end: Self.at(9, 10))], tense: true, grid: grid)
        #expect(phases.map(\.kind) == [.workout, .active])
        #expect(phases[0].from == Self.at(8, 45) && phases[0].to == Self.at(9, 30))
        #expect(phases[1].from == Self.at(9, 30) && phases[1].to == Self.at(12, 0))
    }

    @Test func symbolsKeepTheirPlace() {
        typealias Item = RibbonLane.Item
        let free = RibbonLane.place([Item(start: 0, width: 100, weight: 6), Item(start: 200, width: 6, weight: 4)], in: 300, minimum: 22)
        #expect(free == [0...100, 192...214])
        // Two that touch share the distance, the third has no room and the least weight.
        let tight = RibbonLane.place([Item(start: 100, width: 10, weight: 5), Item(start: 112, width: 10, weight: 1), Item(start: 124, width: 10, weight: 4)], in: 300, minimum: 22)
        #expect(tight[0] != nil && tight[1] == nil && tight[2] != nil)
        #expect(RibbonLane.place([Item(start: 295, width: 5, weight: 1)], in: 300, minimum: 22) == [278...300])
        #expect(RibbonLane.place([], in: 300, minimum: 22).isEmpty)
        #expect(RibbonLane.place([Item(start: 0, width: 5, weight: 1)], in: 10, minimum: 22) == [0...10])
    }

    @Test func smoothLinesNeverOvershoot() {
        let points = [0, 40, 10, 10, 90, 85].enumerated().map { CGPoint(x: Double($0.offset) * 10, y: Double($0.element)) }
        let steps = Geometry.smooth(points)
        #expect(steps.count == 5 && steps.last?.end == points.last)
        for (index, step) in steps.enumerated() {
            let low = min(points[index].y, points[index + 1].y) - 1e-9, high = max(points[index].y, points[index + 1].y) + 1e-9
            #expect((low...high).contains(step.first.y) && (low...high).contains(step.second.y))
        }
        #expect(Geometry.smooth([.zero]).isEmpty)
        #expect(Geometry.cut([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)], from: 2, to: 8) == [CGPoint(x: 2, y: 2), CGPoint(x: 8, y: 8)])
        #expect(Geometry.cut([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)], from: 8, to: 2).isEmpty)
    }

    @Test func aDayWithoutAnythingIsEmpty() {
        var record = Self.record
        record.energy.curve = []
        record.stress.bins = []
        #expect(DayRibbon.energy(record).isEmpty)
        #expect(DayRibbon.stress(record).isEmpty)
    }

    @Test func aNightWithoutAScoreIsStillSleep() throws {
        var record = Self.record
        record.night = nil
        let sleep = try #require(DayRibbon.energy(record).phases.first)
        #expect(sleep.kind == .sleep)
        #expect(try #require(sleep.change) > 40)
    }

    /// Heart rate has a line through everything, workouts included.
    @Test func heartRateHasNoGapInAWorkout() throws {
        let ribbon = DayRibbon.heart(Self.record, health: Self.demo.health, isToday: true)
        let workout = try #require(ribbon.pieces.first { $0.phase?.kind == .workout })
        #expect(workout.points.count == 11)
        #expect(try #require(workout.phase?.average) > 100)
        #expect(try #require(ribbon.highest).value <= ribbon.scale.upperBound - 3 && (try #require(ribbon.lowest)).value >= ribbon.scale.lowerBound)
        #expect(ribbon.lines.count == 3)
    }

    @Test func strainOnlyCountsWhatAddedSomething() throws {
        let ribbon = DayRibbon.strain(Self.record, isToday: true)
        #expect(ribbon.phases.first { $0.kind == .sleep }?.change == nil)
        #expect(try #require(ribbon.phases.first { $0.kind == .workout }?.change) > 10)
        #expect(ribbon.domain.lowerBound == Self.today.start(in: Self.zone))
        #expect(ribbon.now?.value == Self.record.strain.curve.last)
    }

    @Test func caffeineGoesOnAsAForecast() throws {
        let curve = CaffeineModel().curve(Self.record.caffeineDoses, from: Self.today.start(in: Self.zone), to: Self.today.end(in: Self.zone))
        let ribbon = DayRibbon.caffeine(Self.record, curve: curve, now: Self.demo.now)
        #expect(ribbon.pieces.last?.isForecast == true && ribbon.pieces.last?.points.first == ribbon.now)
        #expect(ribbon.marks.count == Self.record.caffeineDoses.count)
        #expect(ribbon.scale.upperBound >= (curve.map(\.value).max() ?? 0))
        #expect(Set(ribbon.phases.map(\.kind)).isSubset(of: [.sleep, .nap]))
        // The number above the night is the one of the sleep page, not the time from falling asleep to waking up.
        let phase = try #require(ribbon.phases.first { $0.kind == .sleep }), night = try #require(Self.record.night)
        #expect(ribbon.number(phase) == HeraFormat.duration(minutes: night.asleepMinutes) && night.asleepMinutes < phase.end.timeIntervalSince(phase.start) / 60)
    }

    @Test func numbersAreShort() throws {
        #expect(DayRibbon.signed(63.7) == "+64" && DayRibbon.signed(-22.6) == "−23")
        #expect(["+0,6", "+0.6"].contains(DayRibbon.signed(0.6)) && DayRibbon.signed(0.97) == "+1")
        let night = try #require(Self.stress.phases.first { $0.kind == .sleep }), workout = try #require(Self.stress.phases.first { $0.kind == .workout })
        #expect(Self.stress.number(night).hasPrefix("Ø"))
        #expect(Self.stress.number(workout) == HeraFormat.duration(minutes: 56))
        let energy = try #require(Self.energy.phases.first { $0.kind == .workout })
        #expect(Self.energy.spoken(energy, name: "X").contains("X, 11:36"))
        #expect(energy.metric == nil && energy.symbol == ActivityKind.strength.symbol)
    }

    @Test func gapsHaveTheSameWidth() {
        typealias Piece = RibbonSeam.Piece
        // Ordinary time makes room for a phase, the longer of two phases for the shorter one, and a tiny rest disappears.
        #expect(RibbonSeam.trim([Piece(from: 0, to: 100, isPhase: true), Piece(from: 100, to: 130, isPhase: false), Piece(from: 130, to: 140, isPhase: true)], gap: 6)
            == [0...100, 106...124, 130...140])
        #expect(RibbonSeam.trim([Piece(from: 0, to: 100, isPhase: true), Piece(from: 100, to: 110, isPhase: true)], gap: 6) == [0...94, 100...110])
        #expect(RibbonSeam.trim([Piece(from: 0, to: 50, isPhase: true), Piece(from: 50, to: 58, isPhase: false), Piece(from: 58, to: 90, isPhase: true)], gap: 6)[1] == nil)
        // A gap that is there already stays as it is.
        #expect(RibbonSeam.trim([Piece(from: 0, to: 50, isPhase: false), Piece(from: 60, to: 90, isPhase: false)], gap: 6) == [0...50, 60...90])
        #expect(RibbonSeam.trim([Piece(from: 10, to: 12, isPhase: true)], gap: 6) == [9...13])
        #expect(RibbonSeam.trim([], gap: 6).isEmpty)
    }

    @Test func mindfulTimeComesWithTheRecord() throws {
        #expect(Self.record.mindful?.count == 2)
        #expect(Self.energy.phases.filter { $0.kind == .mindful }.map(\.start) == [Self.at(10, 20)])
        // Records from before have none and are still read.
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.record)) as? [String: Any])
        old["mindful"] = nil
        let read = try JSONDecoder().decode(DayRecord.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(read.mindful == nil && !DayRibbon.energy(read).phases.contains { $0.kind == .mindful })
    }
}
