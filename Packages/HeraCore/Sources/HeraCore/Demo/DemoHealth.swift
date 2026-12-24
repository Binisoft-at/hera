import Foundation
import HeraBase

/// Apple Health of a made-up person, for screenshots, the demo mode and tests. The same days always give the same numbers.
public struct DemoHealth: Sendable {
    public static let profile = Profile(birthDay: DayKey(year: 1990, month: 5, day: 14), sex: .male, heightCm: 180, weightKg: 77.5,
                                        vo2Max: 46, sleepGoalMinutes: 480)

    public let days: [HealthDay]
    public let strength: [StrengthSession]
    private static let source = (id: "com.apple.health.demo", name: "Demo Watch", product: "Watch7,3")

    /// - Parameters:
    ///   - count: days up to `now`, today included.
    ///   - hasEarlyStart: today began with a meditation and a ride on the bike. The day people look at then has more than a night in it, long
    ///     before the training in the evening.
    ///   - hasGeorge: strength training comes from George with every set. Without him the watch records it, and nobody knows the sets.
    public init(count: Int, now: Date, timeZone: TimeZone, hasEarlyStart: Bool = false, hasGeorge: Bool = true) {
        let today = DayKey(now, timeZone: timeZone), first = today - (count - 1)
        var builder = Builder(first: first, today: today, now: now, timeZone: timeZone, hasEarlyStart: hasEarlyStart, hasGeorge: hasGeorge)
        for day in DayKey.range(first, today) { builder.night(before: day) }
        for day in DayKey.range(first, today) { builder.day(day) }
        days = builder.result()
        strength = builder.strength
    }

    /// A small generator with a fixed start, so nothing depends on chance.
    struct Dice {
        private var state: UInt64

        init(_ seed: Int) { state = UInt64(bitPattern: Int64(seed)) &* 0x9E37_79B9_7F4A_7C15 ^ 0xD1B5_4A32_D192_ED03 }

        mutating func next() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state >> 11) / Double(1 << 53)
        }

        mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * next() }
        /// Roughly a bell curve.
        mutating func around(_ middle: Double, _ spread: Double) -> Double {
            middle + spread * (next() + next() + next() + next() - 2) * 1.7
        }
    }

    private struct Builder {
        let first: DayKey, today: DayKey, now: Date, timeZone: TimeZone, hasEarlyStart: Bool, hasGeorge: Bool
        var days: [DayKey: HealthDay] = [:]
        var strength: [StrengthSession] = []
        var wake: [DayKey: Date] = [:], asleep: [DayKey: Date] = [:]

        init(first: DayKey, today: DayKey, now: Date, timeZone: TimeZone, hasEarlyStart: Bool, hasGeorge: Bool) {
            (self.first, self.today, self.now, self.timeZone, self.hasEarlyStart, self.hasGeorge) = (first, today, now, timeZone, hasEarlyStart, hasGeorge)
            for day in DayKey.range(first - 1, today) {
                let length = Int(day.end(in: timeZone).timeIntervalSince(day.start(in: timeZone)) / 60)
                days[day] = HealthDay(day: day, timeZoneID: timeZone.identifier, minuteCount: length)
            }
        }

        func dice(_ day: DayKey, _ salt: Int) -> Dice {
            var dice = Dice(day.number * 31 + salt)
            for _ in 0..<4 { _ = dice.next() }
            return dice
        }

        /// 0 = Monday … 6 = Sunday.
        func weekday(_ day: DayKey) -> Int { day.weekday - 1 }

        /// How far the body is from its usual state: a slow wave, a cold two weeks ago and the training of the day before.
        func burden(_ day: DayKey) -> Double {
            let wave = 0.35 * sin(Double(day.number) / 9)
            let severity: [Double] = [0.6, 1.9, 2.4, 1.6, 0.8]
            let ill = day - (today - 16)
            let cold: Double = severity.indices.contains(ill) ? severity[ill] : 0
            let training: [Double] = [0.5, 0, 0.7, 0, 0.4, 0.9, 0]
            let trained: Double = training[weekday(day - 1)]
            return wave + cold + 0.6 * trained - 0.25
        }

        func isIll(_ day: DayKey) -> Bool { (0...4).contains(day - (today - 16)) }

        mutating func put(_ date: Date, _ change: (inout HealthDay, Int) -> Void) {
            let day = DayKey(date, timeZone: timeZone)
            guard date <= now, var health = days[day], let minute = health.minute(of: date) else { return }
            days[day] = nil
            change(&health, minute)
            days[day] = health
        }

        mutating func add(_ start: Date, _ change: (inout HealthDay) -> Void) {
            guard start <= now, days[DayKey(start, timeZone: timeZone)] != nil else { return }
            change(&days[DayKey(start, timeZone: timeZone)]!)
        }

        // MARK: Night

        mutating func night(before day: DayKey) {
            var dice = dice(day, 1)
            let isFree = weekday(day) >= 5, load = burden(day)
            let bed = day.start(in: timeZone).addingTimeInterval(60 * dice.around(isFree ? 25 : -42, 16))
            var time = bed.addingTimeInterval(60 * dice.between(6, 19))
            asleep[day] = time
            let end = day.start(in: timeZone).addingTimeInterval(60 * dice.around(isFree ? 490 : 412, 9))
            var pieces: [(SleepStageKind, Double)] = []
            let deepPerCycle: [Double] = [34, 24, 12, 5, 0, 0], remPerCycle: [Double] = [9, 18, 26, 31, 34, 34]
            for cycle in 0..<6 {
                pieces.append((.core, dice.between(14, 24)))
                pieces.append((.deep, max(0, dice.around(deepPerCycle[cycle], 4))))
                pieces.append((.core, dice.between(16, 28)))
                pieces.append((.rem, max(3, dice.around(remPerCycle[cycle], 5))))
                if dice.next() < 0.45 + 0.1 * load { pieces.append((.awake, dice.between(2, 6 + 3 * max(0, load)))) }
            }
            func segment(_ from: Date, _ to: Date, _ stage: SleepStageKind) -> SleepSegmentRecord {
                SleepSegmentRecord(start: from, end: to, stage: stage, sourceID: DemoHealth.source.id, sourceName: DemoHealth.source.name,
                                   productType: DemoHealth.source.product)
            }
            add(bed) { $0.sleep.append(segment(bed, time, .awake)) }
            for (stage, minutes) in pieces where minutes >= 1 && time < end {
                let stop = min(end, time.addingTimeInterval(60 * minutes))
                add(time) { $0.sleep.append(segment(time, stop, stage)) }
                time = stop
            }
            wake[day] = time

            let start = asleep[day]!, length = time.timeIntervalSince(start) / 60
            for minute in 0..<Int(length) {
                let share = Double(minute) / length
                let settling: Double = 4.5 * (1 - share) * (1 - share), breathing: Double = 1.4 * sin(Double(minute) / 14)
                let rate: Double = 51.5 + 2.6 * load + settling + breathing + dice.between(-1.2, 1.2)
                put(start.addingTimeInterval(60 * Double(minute))) { $0.heartRate[$1] = rate; $0.motion[$1] = 0 }
            }
            for reading in 0..<7 {
                let at = start.addingTimeInterval(60 * length * (Double(reading) + 0.5) / 7)
                let hrv = exp(dice.around(log(58) - 0.13 * load, 0.12)), breaths = dice.around(14.1 + 0.32 * max(0, load), 0.35)
                let oxygen = min(100, dice.around(96.6 - 0.25 * max(0, load), 0.7))
                let noise = dice.around(31, 4)
                add(at) {
                    $0.hrv.append(HRVSample(kind: .beatRMSSD, date: at, milliseconds: hrv))
                    $0.respiratoryRate.append(TimedSample(start: at, value: breaths))
                    $0.oxygen.append(TimedSample(start: at, value: oxygen))
                    $0.sound.append(TimedSample(start: at, end: at.addingTimeInterval(1_800), value: noise))
                }
            }
            let temperature = dice.around(34.9 + 0.16 * max(0, load), 0.09), events = max(0, dice.around(2.4, 0.9)), stop = time
            add(start) {
                $0.wristTemperature.append(TimedSample(start: start, end: stop, value: temperature))
                $0.breathingDisturbances.append(TimedSample(start: start, end: stop, value: events))
            }
        }

        // MARK: Day

        mutating func day(_ day: DayKey) {
            var dice = dice(day, 2)
            let weekday = weekday(day), load = burden(day), midnight = day.start(in: timeZone)
            func at(_ hour: Double) -> Date { midnight.addingTimeInterval(3_600 * hour) }
            let up = wake[day] ?? at(7), down = asleep[day + 1] ?? at(23.3)
            var walks: [(from: Date, to: Date)] = [(up.addingTimeInterval(2_400), up.addingTimeInterval(2_400 + 60 * dice.between(9, 16)))]
            walks.append((at(12.4), at(12.4 + dice.between(0.2, 0.45))))
            walks.append((at(17.3), at(17.3 + dice.between(0.15, 0.5))))
            if weekday == 6 { walks.append((at(14.5), at(14.5 + dice.between(1, 1.7)))) }

            // Quiet hours at a desk, a tense stretch around ten and three.
            var minute = up
            while minute < min(down, now) {
                let hour = minute.timeIntervalSince(midnight) / 3_600
                let morning: Double = 7 * exp(-pow((hour - 10.3) / 0.9, 2)), afternoon: Double = 9 * exp(-pow((hour - 15.2) / 0.8, 2))
                let tense: Double = weekday < 5 ? morning + afternoon : 0
                let isMoving = dice.next() < 0.13
                let moving: Double = isMoving ? dice.between(8, 20) : 0, drift: Double = 2.5 * sin(hour * 2.1)
                let rate: Double = 64 + 2.4 * load + tense + moving + drift + dice.between(-2.5, 2.5)
                let steps = isMoving ? dice.between(12, 45) : 0
                put(minute) { $0.heartRate[$1] = rate; $0.motion[$1] = isMoving ? 1 : 0; $0.steps[$1] = steps; $0.effort[$1] = isMoving ? 2.2 : 1.3 }
                minute = minute.addingTimeInterval(60)
            }
            for walk in walks { move(walk.from, walk.to, rate: 98, spread: 5, steps: 108, effort: 3.6, &dice) }
            if hasEarlyStart, day == today { earlyStart(day, up: up) }
            if !isWithoutSport(day) { sport(day, weekday, &dice) }
            totals(day, up: up, &dice)
        }

        /// Its own dice: every other number stays the same. On Saturday the long run follows, that is enough.
        mutating func earlyStart(_ day: DayKey, up: Date) {
            var dice = dice(day, 3)
            let quiet = up.addingTimeInterval(1_200), start = up.addingTimeInterval(4_200), end = start.addingTimeInterval(60 * dice.between(22, 27).rounded())
            if quiet.addingTimeInterval(600) <= now { add(quiet) { $0.mindful.append(DateInterval(start: quiet, duration: 600)) } }
            guard weekday(day) != 5, end <= now else { return }
            move(start, end, rate: 121, spread: 6, steps: 0, effort: 5.5, &dice)
            let minutes = end.timeIntervalSince(start) / 60
            let ride = WorkoutRecord(id: id(day, 3), kind: .cycling, start: start, end: end, activeKcal: (minutes * 6.8).rounded(), distanceMeters: (minutes * 31).rounded() * 10,
                                     effort: 3, averageHeartRate: 118, maxHeartRate: 131, peakHeartRate: 128, sourceName: DemoHealth.source.name)
            add(start) { $0.workouts.append(ride) }
        }

        func isWithoutSport(_ day: DayKey) -> Bool { isIll(day) || isIll(day - 1) || isIll(day - 2) }

        mutating func move(_ from: Date, _ to: Date, rate: Double, spread: Double, steps: Double, effort: Double, _ dice: inout Dice) {
            var minute = from
            while minute < to {
                let warm = min(1, minute.timeIntervalSince(from) / 300 + 0.45)
                let bpm = 70 + (rate - 70) * warm + dice.between(-spread, spread), taps = steps * dice.between(0.9, 1.1)
                put(minute) { $0.heartRate[$1] = bpm; $0.motion[$1] = 1; $0.steps[$1] = taps; $0.effort[$1] = effort }
                minute = minute.addingTimeInterval(60)
            }
        }

        /// Push, pull and legs on Monday, Wednesday and Friday, an easy run on Tuesday, a long one on Saturday.
        mutating func sport(_ day: DayKey, _ weekday: Int, _ dice: inout Dice) {
            let start = day.start(in: timeZone).addingTimeInterval(3_600 * (weekday == 5 ? 9.8 : 18.1) + 60 * dice.between(0, 20))
            // No two workouts are alike: a few beats up or down, and energy and distance follow the minutes.
            let form = Double(day.number * 5 % 7 - 3)
            func workout(_ kind: ActivityKind, _ minutes: Double, rate: Double, spread: Double, steps: Double, effort: Double, kcal: Double,
                         metersPerMinute: Double? = nil, session: UUID? = nil, sets: Int? = nil) -> WorkoutRecord {
                let end = start.addingTimeInterval(60 * minutes), rate = rate + form
                let energy = (minutes * kcal * (1 + 0.01 * form)).rounded(), meters = metersPerMinute.map { (minutes * ($0 + form) / 10).rounded() * 10 }
                move(start, end, rate: rate, spread: spread, steps: steps, effort: effort > 6 ? 9 : 6, &dice)
                return WorkoutRecord(id: id(day, 1), kind: kind, start: start, end: end, activeKcal: energy, distanceMeters: meters,
                                     effort: effort, averageHeartRate: rate - 3, maxHeartRate: rate + spread + 3, peakHeartRate: rate + spread,
                                     sourceName: session == nil ? DemoHealth.source.name : "George", georgeSessionID: session, georgeCompletedSets: sets)
            }
            let record: WorkoutRecord
            switch weekday {
            case 0, 2, 4:
                let session = lift(day, weekday, start: start, &dice)
                record = workout(.strength, session.end.timeIntervalSince(start) / 60, rate: 118, spread: 17, steps: 8, effort: session.effort ?? 7,
                                 kcal: 8.4, session: hasGeorge ? session.id : nil, sets: hasGeorge ? session.sets.count : nil)
            case 1: record = workout(.running, dice.between(32, 41), rate: 141, spread: 5, steps: 164, effort: 5, kcal: 11.3, metersPerMinute: 172)
            case 5: record = workout(.running, dice.between(58, 74), rate: 154, spread: 8, steps: 168, effort: 8, kcal: 11.9, metersPerMinute: 178)
            default: return
            }
            guard record.end <= now else { return }
            add(start) { $0.workouts.append(record) }
        }

        func id(_ day: DayKey, _ part: Int) -> UUID {
            let hex = String(format: "%012x", day.number * 16 + part)
            return UUID(uuidString: "DE300000-0000-4000-8000-" + hex)!
        }

        mutating func lift(_ day: DayKey, _ weekday: Int, start: Date, _ dice: inout Dice) -> StrengthSession {
            typealias Plan = (name: String, sets: Int, reps: Int, kg: Double, muscles: [MuscleShare])
            let push: [Plan] = [("Bankdrücken", 4, 7, 82.5, [MuscleShare(.chest, 1), MuscleShare(.triceps, 0.5), MuscleShare(.shoulders, 0.5)]),
                                ("Schulterdrücken", 3, 9, 50, [MuscleShare(.shoulders, 1), MuscleShare(.triceps, 0.5)]),
                                ("Trizepsdrücken", 3, 12, 30, [MuscleShare(.triceps, 1)])]
            let pull: [Plan] = [("Kreuzheben", 3, 5, 135, [MuscleShare(.lowerBack, 1), MuscleShare(.glutes, 0.5), MuscleShare(.hamstrings, 0.5)]),
                                ("Klimmzüge", 4, 8, 77, [MuscleShare(.lats, 1), MuscleShare(.biceps, 0.5)]),
                                ("Rudern", 3, 10, 70, [MuscleShare(.upperBack, 1), MuscleShare(.biceps, 0.5)])]
            let legs: [Plan] = [("Kniebeuge", 4, 6, 110, [MuscleShare(.quads, 1), MuscleShare(.glutes, 0.5)]),
                                ("Beinbeuger", 3, 11, 45, [MuscleShare(.hamstrings, 1)]), ("Wadenheben", 4, 12, 80, [MuscleShare(.calves, 1)])]
            let plan = weekday == 0 ? push : weekday == 2 ? pull : legs
            var time = start.addingTimeInterval(420), sets: [StrengthSession.SetEntry] = []
            let growth = 1 - 0.0004 * Double(today - day)
            for exercise in plan {
                for number in 0..<exercise.sets {
                    time = time.addingTimeInterval(dice.between(170, 230))
                    sets.append(.init(exercise: exercise.name, kind: .working, reps: exercise.reps - number / 2,
                                      weightKg: (exercise.kg * growth / 2.5).rounded() * 2.5, rir: Double(max(0, 3 - number)), muscles: exercise.muscles,
                                      doneAt: time))
                }
            }
            let names = [0: "Push", 2: "Pull", 4: "Beine"]
            let session = StrengthSession(id: id(day, 2), title: names[weekday] ?? "Training", start: start, end: time.addingTimeInterval(240),
                                          effort: dice.around(7.4, 0.6), sets: sets)
            if hasGeorge, session.end <= now { strength.append(session) }
            return session
        }

        mutating func totals(_ day: DayKey, up: Date, _ dice: inout Dice) {
            guard var health = days[day] else { return }
            let start = day.start(in: timeZone), share = Stats.clamp(now.timeIntervalSince(start) / day.end(in: timeZone).timeIntervalSince(start), 0, 1)
            let awake = Stats.clamp((now.timeIntervalSince(up)) / (15.5 * 3_600), 0, 1), isToday = day == today
            let steps = health.steps.values.compactMap { $0 }.reduce(0, +), sport = health.workouts.reduce(0) { $0 + ($1.activeKcal ?? 0) }
            health.totals[.steps] = steps.rounded()
            health.totals[.distanceWalkRun] = (steps * 0.00076 * 100).rounded() / 100
            health.totals[.activeEnergy] = (steps * 0.038 + sport + 120 * awake).rounded()
            health.totals[.basalEnergy] = (1_790 * share).rounded()
            health.totals[.exerciseMinutes] = (health.workouts.reduce(0) { $0 + $1.activeMinutes } + 22 * awake).rounded()
            health.totals[.standHours] = (12 * awake).rounded()
            health.totals[.flights] = (dice.between(6, 17) * awake).rounded()
            health.totals[.daylight] = (dice.between(35, 95) * awake).rounded()
            health.totals[.walkingHeartRate] = dice.around(97 + 2 * burden(day), 2).rounded()
            health.totals[.walkingSteadiness] = dice.around(91, 1)
            health.totals[.walkingSpeed] = dice.around(5.2, 0.1)
            if day.number % 6 == 0 { health.totals[.vo2Max] = 46.4 - 0.003 * Double(today - day) + dice.between(-0.3, 0.3) }
            if day.number % 3 == 0 { health.totals[.weight] = ((77.2 + 0.006 * Double(today - day) + dice.between(-0.5, 0.5)) * 10).rounded() / 10 }
            if day.number % 7 == 0 { health.totals[.bodyFat] = 15.4 + 0.004 * Double(today - day) + dice.between(-0.4, 0.4) }
            if day.number % 5 == 0 { health.totals[.heartRateRecovery] = dice.around(33, 3).rounded() }
            health.restingHeartRate = isToday && awake < 0.15 ? nil : dice.around(55.5 + 2.4 * burden(day), 0.8).rounded()

            // Food comes in with the meals; about one day in nine wasn't logged.
            let meals: Double = !isToday || awake > 0.8 ? 1 : awake > 0.42 ? 0.65 : awake > 0.1 ? 0.27 : 0
            if meals > 0, dice.next() > 0.11 || isToday {
                // 0 = a careful day, 1 = pizza and a dessert; more often at the weekend.
                let treat: Double = Stats.clamp(dice.around(weekday(day) >= 4 ? 0.62 : 0.3, 0.3), 0, 1)
                let kcal: Double = dice.around(2_500 + 420 * treat, 150) * meals
                let protein: Double = 0.265 - 0.095 * treat, fat: Double = 0.29 + 0.09 * treat
                let macros: [(MetricID, Double)] = [
                    (.calories, kcal), (.protein, kcal * protein / 4), (.fat, kcal * fat / 9), (.carbs, kcal * (1 - protein - fat) / 4),
                    (.saturatedFat, kcal * (0.085 + 0.06 * treat) / 9), (.fiber, kcal * (0.0135 - 0.0065 * treat)),
                    (.sugar, kcal * (0.07 + 0.09 * treat) / 4), (.sodium, kcal * (0.85 + 0.5 * treat)), (.potassium, kcal * (1.4 - 0.35 * treat)),
                ]
                for (metric, value) in macros { health.totals[metric] = (value * dice.between(0.93, 1.07)).rounded() }
                health.totals[.water] = (dice.around(2_250, 260) * awake / 50).rounded() * 50
            }
            for hour in [7.6, 10.1, 14.2] where hour < 14 || dice.next() < 0.5 {
                let date = start.addingTimeInterval(3_600 * hour)
                if date <= now { health.caffeine.append(TimedSample(start: date, value: 85)) }
            }
            if !health.caffeine.isEmpty { health.totals[.caffeine] = health.caffeine.reduce(0) { $0 + $1.value } }
            if dice.next() < 0.6 {
                let from = start.addingTimeInterval(3_600 * 21.4), to = from.addingTimeInterval(600)
                if to <= now { health.mindful.append(DateInterval(start: from, end: to)) }
            }
            if !health.mindful.isEmpty { health.totals[.mindfulMinutes] = health.mindful.coveredMinutes }
            health.readAt = now
            days[day] = health
        }

        func result() -> [HealthDay] { days.values.filter { $0.day >= first - 1 }.sorted { $0.day < $1.day } }
    }
}
