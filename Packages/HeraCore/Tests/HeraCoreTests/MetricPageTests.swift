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
            #expect(MetricScale.of(.sleepBank)?.zone(at: -6)?.title == SleepBank(balanceMinutes: -360, debtMinutes: 360, needMinutes: 480, nights: []).title)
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
            #expect(delta(.bedtime, usual: -60, today: -30)?.text == "30m später")
            #expect(delta(.timeAsleep, usual: 420, today: 395)?.text == "−25m")
            #expect(delta(.oxygen, usual: 97, today: 97.2)?.text == "Wie sonst")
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
