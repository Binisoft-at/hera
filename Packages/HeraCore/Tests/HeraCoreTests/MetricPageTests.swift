import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraBio
import HeraLoad
import HeraReadiness
import HeraSleep

@Suite("What a metric's page is made of")
struct MetricPageTests {
    @Test("Every metric belongs to exactly one family")
    func families() {
        let all = MetricID.families.flatMap { $0 }
        #expect(all.count == MetricID.allCases.count)
        #expect(Set(all) == Set(MetricID.allCases))
        #expect(MetricID.hrv.family.first == .recovery)
    }

    @Test("The gauge uses the engines' own words", arguments: [true, false])
    func words(_ german: Bool) throws {
        try HeraLanguage.$forced.withValue(german) {
            for value in stride(from: 0.0, through: 100, by: 0.5) {
                #expect(MetricScale.of(.strain)?.zone(at: value)?.title == StrainLevel(strain: value).title)
                #expect(MetricScale.of(.recovery)?.zone(at: value)?.title == LevelBand(value).title)
                #expect(MetricScale.of(.stress)?.zone(at: value)?.title == LevelBand(value).title)
                #expect(MetricScale.of(.sleepScore)?.zone(at: value)?.title == SleepBand(score: value).title)
                #expect(MetricScale.of(.nutrition)?.zone(at: value)?.title == NutritionBand(score: value).title)
            }
            let sleep = try #require(MetricScale.of(.sleepScore))
            #expect(sleep.zones.count == 4)
            #expect(sleep.zones.first?.tone == .low)
            #expect(sleep.zones.last?.tone == .good)
            #expect(sleep.zones.map(\.low) == [0, 55, 70, 85])
            #expect(MetricScale.of(.strain)?.zones.allSatisfy { $0.tone == .amount } == true)
            for minutes in stride(from: -720.0, through: 240, by: 0.7) {
                let bank = SleepBank(balanceMinutes: minutes, debtMinutes: max(0, -minutes), needMinutes: 480, nights: [])
                #expect(MetricScale.of(.sleepBank)?.zone(at: minutes / 60)?.title == bank.title, "\(minutes)")
            }
        }
    }

    @Test("Every scale covers its range without gaps", arguments: MetricID.allCases)
    func gaps(_ metric: MetricID) {
        let load = LoadSummary(day: DayKey(Date()), week: 300, usualWeek: 280, ratio: 1.07, status: .productive)
        guard let scale = MetricScale.of(metric, usual: 50...60, load: load, age: 40, sex: .female) else { return }
        #expect(scale.zones.first?.low == scale.range.lowerBound)
        #expect(scale.zones.last?.high == scale.range.upperBound)
        for (a, b) in zip(scale.zones, scale.zones.dropFirst()) { #expect(a.high == b.low) }
        #expect(scale.zones.allSatisfy { !$0.title.isEmpty && $0.low < $0.high })
        #expect(scale.zone(at: .nan) == nil)
    }

    @Test("No scale without something to compare with")
    func nothing() {
        #expect(MetricScale.of(.steps, usual: 5_000...9_000) == nil)
        #expect(MetricScale.of(.hrv) == nil)
        #expect(MetricScale.of(.vo2Max) == nil)
        #expect(MetricScale.of(.cardioLoad) == nil)
        #expect(MetricScale.of(.hrv, usual: 40...60)?.zone(at: 50)?.tone == .good)
        #expect(MetricScale.of(.hrv, usual: 40...60)?.zone(at: 70)?.tone == .different)
    }

    @Test("Outside the usual range the gauge has the colour of the word next to the number")
    func toneOfTheGauge() {
        #expect(MetricScale.of(.hrv, usual: 40...60)?.zone(at: 30)?.tone == .low)
        #expect(MetricScale.of(.restingHeartRate, usual: 50...58)?.zone(at: 65)?.tone == .low)
        #expect(MetricScale.of(.bedtime, usual: -60...30)?.zone(at: 120)?.tone == .middle)
        HeraLanguage.$forced.withValue(true) {
            #expect(MetricScale.of(.bedtime, usual: -60...30)?.zones.map(\.title) == ["Früher", "Normal", "Später"])
        }
    }

    @Test("A scale ends where nothing more can exist")
    func limits() {
        let latency = MetricScale.of(.sleepLatency, usual: 0...15), deep = MetricScale.of(.deepMinutes, usual: 10...70)
        #expect(latency?.range == 0...60 && deep?.range.lowerBound == 0)
        #expect(latency?.zones.map(\.step) == [1, 2] && latency?.zones.allSatisfy { $0.low < $0.high } == true)
        #expect(latency?.zone(at: 0)?.tone == .good && latency?.zone(at: 30)?.tone == .low)
        #expect(MetricScale.of(.oxygen, usual: 95...100)?.range == 88...100)
        #expect(MetricScale.of(.oxygen, usual: 95...100)?.zone(at: 100)?.tone == .good)
        // Hours before midnight are below zero and stay on the scale.
        #expect(MetricScale.of(.bedtime, usual: -260...(-180))?.range.lowerBound == -300)
        #expect(MetricScale.of(.wristTemperature, usual: 32...33)?.range.lowerBound == 31.5)
    }

    @Test("Plus and minus: zero is always on the chart")
    func zero() {
        let today = DayKey(Date())
        #expect(MetricID.sleepBank.info.zero == 0 && MetricID.netEnergy.info.zero == 0 && MetricID.weight.info.zero == nil)
        for value in [-6.0, 3] {
            let chart = ChartData.make(MetricSeries([today: value, today - 1: value]), metric: .sleepBank, range: .month, end: today)
            #expect(chart.axis.first ?? 1 <= 0 && chart.axis.last ?? -1 >= 0)
        }
    }

    @Test("Biological Age zones follow the curve")
    func bioZones() {
        let curve = [(4.0, 2.0), (6, 0.5), (7, -0.5), (8, -0.5), (9, 0.5), (10, 1)].map { BioCurvePoint(x: $0.0, years: $0.1) }
        let zones = BioScale.zones(of: curve)
        #expect(zones.map(\.tone) == [.low, .middle, .good, .middle, .low])
        #expect(zones.first?.low == 4)
        #expect(zones.last?.high == 10)
        #expect(abs((zones.first?.high ?? 0) - 6.45) < 0.001)
        #expect(BioScale.zones(of: []).isEmpty)
    }

    @Test("The demo person sees what sleep and steps do to Biological Age")
    func bioScale() async throws {
        let zone = TimeZone(identifier: "Europe/Vienna") ?? .gmt
        let now = ISO8601DateFormatter().date(from: "2026-12-15T14:00:00Z") ?? Date()
        let world = DemoWorld(now: now, timeZone: zone)
        let calculator = DayCalculator(store: MemoryDayStore(days: world.health.days, files: world.files))
        let inputs = CalculationInputs(person: world.person, answers: world.answers, strength: world.health.strength, now: now, timeZone: zone)
        let result = try #require(try await calculator.run(from: nil, inputs: inputs).bioAge.last { $0.hasNumber })
        for metric in [MetricID.timeAsleep, .steps, .restingHeartRate, .zones23Minutes] {
            let scale = try #require(BioScale.of(metric, in: result))
            #expect(!scale.lines.isEmpty)
            #expect(scale.scale.zones.first?.low == scale.scale.range.lowerBound)
            if let value = scale.row.value, let years = scale.row.years, abs(years) > 0.1 {
                #expect(scale.scale.zone(at: value)?.tone == (years < 0 ? .good : .low))
            }
        }
        #expect(BioScale.of(.hrv, in: result) == nil)
        // The ends of a range come out of a curve and are told in round numbers.
        let steps = try #require(BioScale.of(.steps, in: result))
        let numbers = steps.lines.flatMap { $0.text.split(whereSeparator: { !$0.isNumber && $0 != "," && $0 != "." }).map { $0.filter(\.isNumber) } }.filter { !$0.isEmpty }
        #expect(!numbers.isEmpty && numbers.allSatisfy { $0 == "0" || $0.hasSuffix("00") }, "\(numbers)")
    }

    private static func set(_ name: String, _ kg: Double?, _ reps: Int, _ muscles: [MuscleShare], _ kind: StrengthSession.SetKind = .working) -> StrengthSession.SetEntry {
        StrengthSession.SetEntry(exercise: name, kind: kind, reps: reps, weightKg: kg, muscles: muscles)
    }

    @Test("The difference to the usual value, in the metric's own words")
    func delta() {
        let day = DayKey(Date())
        func delta(_ metric: MetricID, usual: Double, today: Double) -> MetricDelta? {
            var values: [DayKey: Double] = [day: today]
            for back in 1...10 { values[day - back] = usual }
            return MetricDelta(MetricGlance(metric, series: MetricSeries(values), on: day))
        }
        HeraLanguage.$forced.withValue(true) {
            #expect(delta(.hrv, usual: 40, today: 44)?.text == "+4\u{00A0}ms")
            #expect(delta(.steps, usual: 8_000, today: 6_500)?.text == "−1.500")
            #expect(delta(.steps, usual: 8_000, today: 6_500)?.symbol == "arrow.down")
            #expect(delta(.bedtime, usual: -60, today: -30)?.text == "30m" && delta(.bedtime, usual: -60, today: -30)?.symbol == "arrow.right")
            #expect(delta(.bedtime, usual: -60, today: -30)?.spoken.contains("später") == true && delta(.bedtime, usual: -30, today: -60)?.symbol == "arrow.left")
            #expect(delta(.timeAsleep, usual: 420, today: 395)?.text == "−25m")
            #expect(delta(.oxygen, usual: 97, today: 97.2)?.text == "" && delta(.oxygen, usual: 97, today: 97.2)?.symbol == "equal" && delta(.oxygen, usual: 97, today: 97.2)?.spoken == "Wie sonst")
            // Both read 56, although they are half a beat apart; and 7h 0m next to 7h 1m is a minute.
            #expect(delta(.restingHeartRate, usual: 55.6, today: 56.4)?.text == "" && delta(.restingHeartRate, usual: 55.6, today: 56.4)?.symbol == "equal")
            #expect(delta(.timeAsleep, usual: 420.4, today: 420.6)?.text == "+1m")
            #expect(delta(.sleepBank, usual: -1, today: -1.5)?.text == "−30m" && delta(.sleepBank, usual: -1, today: -1.004)?.spoken == "Wie sonst")
        }
        #expect(MetricDelta(MetricGlance(.hrv, series: MetricSeries([day: 40]), on: day)) == nil)
    }

    @Test("Sets and weight per muscle, without warm-ups")
    func muscles() {
        let bench = [MuscleShare(.chest, 1), MuscleShare(.triceps, 0.5)]
        let session = StrengthSession(title: "Push", start: Date(), end: Date(), sets: [
            Self.set("Bench press", 40, 10, bench, .warmup), Self.set("Bench press", 80, 8, bench), Self.set("Bench press", 85, 5, bench),
            Self.set("Dips", nil, 12, [MuscleShare(.triceps, 1)]),
        ])
        let work = MuscleWork.of(session)
        #expect(work.map(\.muscle) == [.chest, .triceps])
        #expect(work.map(\.sets) == [2, 2])
        #expect(work.map(\.volumeKg) == [1_065, 532.5])
        let exercises = ExerciseWork.of(session)
        #expect(exercises.map(\.name) == ["Bench press", "Dips"])
        #expect(exercises.map(\.sets) == [2, 1])
        #expect(exercises.first?.bestText == "85\u{00A0}kg × 5")
        #expect(HeraLanguage.$forced.withValue(true) { exercises.last?.bestText } == "12 Wiederholungen")
    }

    @Test("The muscles of a workout come from its sets, from the sport, or stay unknown")
    func workedMuscles() {
        func workout(_ kind: ActivityKind, minutes: Double = 40) -> WorkoutRecord {
            let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
            return WorkoutRecord(kind: kind, start: start, end: start.addingTimeInterval(minutes * 60))
        }
        // Everything is a little tired, the chest most of all: that was yesterday.
        let freshness = MuscleGroup.allCases.enumerated().map { index, muscle in
            MuscleFreshness(muscle: muscle, freshness: 0.1 + 0.04 * Double(index), state: index < 8 ? .depleted : .recovering)
        }
        let run = WorkedMuscles(workout(.running), session: nil, freshness: freshness)
        #expect(run.origin == .sport && run.list.map(\.muscle) == [.glutes, .hipFlexors, .quads, .hamstrings, .calves])

        let sets = [Self.set("Row", 60, 8, [MuscleShare(.lats, 1), MuscleShare(.biceps, 0.5)]), Self.set("Squat", 40, 8, [MuscleShare(.quads, 1)], .warmup)]
        let session = StrengthSession(title: "Pull", start: Date(), end: Date(), sets: sets)
        let gym = WorkedMuscles(workout(.functionalStrength), session: session, freshness: freshness)
        #expect(gym.origin == .sets && gym.list.map(\.muscle) == [.biceps, .lats], "the sets say more than the sport, and warm-ups don't count")
        let empty = WorkedMuscles(workout(.strength), session: StrengthSession(title: "", start: Date(), end: Date(), sets: []), freshness: freshness)
        #expect(empty.list.isEmpty)

        let walk = WorkedMuscles(workout(.walking), session: nil, freshness: freshness)
        #expect(walk.origin == .unknown && walk.list.map(\.muscle) == Array(MuscleGroup.allCases.prefix(6)))
        #expect(WorkedMuscles(workout(.running, minutes: 3), session: nil, freshness: freshness).origin == .unknown)
        let rested = MuscleGroup.allCases.map { MuscleFreshness(muscle: $0, freshness: 1, state: .recovered) }
        #expect(WorkedMuscles(workout(.walking), session: nil, freshness: rested).list.isEmpty)
        #expect(WorkedMuscles(workout(.running), session: nil, freshness: []).list.isEmpty, "nothing from George yet")
    }

    @Test("The heart rate of a workout across midnight, thinned out")
    func heartRate() throws {
        let day = DayKey(Date()) - 3
        var first = HealthDay(day: day), second = HealthDay(day: day + 1)
        for minute in 0..<first.minuteCount { first.heartRate[minute] = 100 }
        for minute in 0..<second.minuteCount { second.heartRate[minute] = 140 }
        let start = second.start.addingTimeInterval(-3_600)
        let workout = WorkoutRecord(kind: .running, start: start, end: start.addingTimeInterval(7_200), distanceMeters: 20_000)
        let all = workout.heartRate(in: [second, first], minutesAfter: 0, limit: 500)
        #expect(all.count == 120)
        #expect(all.first?.value == 100)
        #expect(all.last?.value == 140)
        let few = workout.heartRate(in: [first, second], limit: 40)
        #expect(few.count <= 40)
        #expect(zip(few, few.dropFirst()).allSatisfy { $0.start < $1.start })
        #expect(workout.paceText == "6:00\u{00A0}/km")
        #expect(WorkoutRecord(kind: .strength, start: start, end: start).heartRate(in: [first]).isEmpty)
        #expect(WorkoutRecord(kind: .strength, start: start, end: start).paceText == nil)
    }
}
