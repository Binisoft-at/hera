#if os(iOS)
import Foundation
import HealthKit
import HeraCore

/// Turns Apple Health into `HealthDay`s. Reads a stretch of days with one query per type, so years of history stay quick.
/// Nothing here decides anything about scores, and nothing is written.
struct HealthReader: Sendable {
    let store: HKHealthStore
    var timeZone: TimeZone = .current
    /// The days being read and where each of them begins and ends.
    private var spans: DaySpans?

    init(store: HKHealthStore) { self.store = store }

    /// Metadata George puts on his workouts.
    private enum George {
        static let session = "GeorgeSessionID"
        static let title = "GeorgeWorkoutTitle"
        static let sets = "GeorgeCompletedSets"
    }

    // MARK: A stretch of days

    /// All days from `first` to `last`. A type that can't be read leaves its fields empty and is named in `failed`.
    /// `known`: time zones of days that were read before, one day on each side included. They stay as they were.
    func read(_ first: DayKey, _ last: DayKey, known: [DayKey: TimeZone]) async -> (days: [HealthDay], failed: [String]) {
        var reader = self
        let spans = DaySpans(from: first, to: last, known: known, today: DayKey(Date(), timeZone: timeZone), current: timeZone)
        reader.spans = spans
        return await reader.read(spans)
    }

    private func read(_ spans: DaySpans) async -> (days: [HealthDay], failed: [String]) {
        guard let span = spans.interval else { return ([], []) }
        var days = Dictionary(uniqueKeysWithValues: spans.spans.map {
            ($0.day, HealthDay(day: $0.day, timeZoneID: $0.timeZone.identifier, minuteCount: $0.minuteCount))
        })
        var failed: [String] = []

        func attempt(_ name: String, _ work: () async throws -> Void) async {
            do { try await work() } catch { failed.append("\(name): \(error.localizedDescription)") }
        }

        await attempt("totals") { try await readTotals(span, spans, into: &days) }
        await attempt("heart rate") { try await readMinutes(span, into: &days) }
        await attempt("sleep") { try await readSleep(span, into: &days) }
        await attempt("night values") { try await readNightValues(span, into: &days) }
        await attempt("workouts") { try await readWorkouts(span, into: &days) }
        await attempt("mind") { try await readMind(span, into: &days) }
        await attempt("daylight") { try await readDaylight(span, into: &days) }
        await attempt("glucose") { try await readGlucose(span, into: &days) }
        let now = Date()
        return (spans.spans.compactMap { span in
            var day = days[span.day]
            day?.readAt = now
            return day
        }, failed)
    }

    private func predicate(_ span: DateInterval) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: span.start, end: span.end, options: .strictStartDate)
    }

    private func key(_ date: Date) -> DayKey { spans?.day(of: date) ?? DayKey(date, timeZone: timeZone) }

    // MARK: Day totals

    private func readTotals(_ span: DateInterval, _ spans: DaySpans, into days: inout [DayKey: HealthDay]) async throws {
        for item in HealthTypes.daily {
            for statistics in try await daily(item.type, item.options, spans) {
                let quantity: HKQuantity? = if item.options.contains(.cumulativeSum) {
                    statistics.sumQuantity()
                } else if item.options.contains(.mostRecent) {
                    statistics.mostRecentQuantity()
                } else {
                    statistics.averageQuantity()
                }
                guard let value = quantity?.doubleValue(for: item.unit), value.isFinite else { continue }
                days[key(statistics.startDate)]?.totals[item.metric] = value * item.scale
            }
        }
        for statistics in try await daily(HKQuantityType(.restingHeartRate), .mostRecent, spans) {
            guard let value = statistics.mostRecentQuantity()?.doubleValue(for: HealthTypes.bpm) else { continue }
            days[key(statistics.startDate)]?.restingHeartRate = value
            days[key(statistics.startDate)]?.totals[.restingHeartRate] = value
        }
        for sample in try await categories(.appleStandHour, span) where sample.value == HKCategoryValueAppleStandHour.stood.rawValue {
            days[key(sample.startDate)]?.totals[.standHours, default: 0] += 1
        }
    }

    /// One value per day. Days of another length, around a flight or a clock change, are asked for on their own.
    private func daily(_ type: HKQuantityType, _ options: HKStatisticsOptions, _ spans: DaySpans) async throws -> [HKStatistics] {
        var result: [HKStatistics] = []
        for stretch in spans.evenStretches {
            // A sample that reaches over the border also gives a part of the day outside, which the next stretch knows better.
            result += try await collection(type, options, stretch.interval, every: DateComponents(minute: stretch.minutesPerDay))
                .filter { $0.startDate >= stretch.interval.start && $0.startDate < stretch.interval.end }
        }
        return result
    }

    // MARK: Minute by minute

    private func readMinutes(_ span: DateInterval, into days: inout [DayKey: HealthDay]) async throws {
        let heart = HKQuantityType(.heartRate)
        let minute = DateComponents(minute: 1)
        for statistics in try await collection(heart, .discreteAverage, span, every: minute) {
            guard let value = statistics.averageQuantity()?.doubleValue(for: HealthTypes.bpm) else { continue }
            set(\.heartRate, value, at: statistics.startDate, in: &days)
        }
        // The watch marks each reading as "moving" or "still". Two small queries are far cheaper than loading every sample.
        for (context, value) in [(HKHeartRateMotionContext.sedentary, 0.0), (.active, 1.0)] {
            let marked = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyHeartRateMotionContext,
                                                     allowedValues: [NSNumber(value: context.rawValue)])
            for statistics in try await collection(heart, .discreteAverage, span, every: minute, and: marked)
            where statistics.averageQuantity() != nil {
                set(\.motion, value, at: statistics.startDate, in: &days)
            }
        }
        for statistics in try await collection(HKQuantityType(.stepCount), .cumulativeSum, span, every: minute) {
            guard let value = statistics.sumQuantity()?.doubleValue(for: .count()), value > 0 else { continue }
            set(\.steps, value, at: statistics.startDate, in: &days)
        }
        for statistics in try await collection(HKQuantityType(.physicalEffort), .discreteAverage, span, every: minute) {
            guard let value = statistics.averageQuantity()?.doubleValue(for: HealthTypes.met) else { continue }
            set(\.effort, value, at: statistics.startDate, in: &days)
        }
    }

    private func set(_ track: WritableKeyPath<HealthDay, MinuteTrack>, _ value: Double, at date: Date, in days: inout [DayKey: HealthDay]) {
        let day = key(date)
        guard let minute = days[day]?.minute(of: date) else { return }
        days[day]?[keyPath: track][minute] = value
    }

    // MARK: Sleep and night values

    private func readSleep(_ span: DateInterval, into days: inout [DayKey: HealthDay]) async throws {
        for sample in try await categories(.sleepAnalysis, span) {
            guard let stage = HealthTypes.stage(sample.value), sample.endDate > sample.startDate else { continue }
            let source = sample.sourceRevision.source
            days[key(sample.startDate)]?.sleep.append(SleepSegmentRecord(
                start: sample.startDate, end: sample.endDate, stage: stage, sourceID: source.bundleIdentifier,
                sourceName: source.name, productType: sample.sourceRevision.productType))
        }
    }

    private func readNightValues(_ span: DateInterval, into days: inout [DayKey: HealthDay]) async throws {
        for sample in try await quantities(HKQuantityType(.heartRateVariabilitySDNN), span) {
            days[key(sample.startDate)]?.hrv.append(HRVSample(kind: .sdnn, date: sample.startDate,
                                                             milliseconds: sample.quantity.doubleValue(for: HealthTypes.milliseconds)))
        }
        if let native = HealthTypes.nativeRMSSD, native.is(compatibleWith: HealthTypes.milliseconds) {
            for sample in try await quantities(native, span) {
                days[key(sample.startDate)]?.hrv.append(HRVSample(kind: .nativeRMSSD, date: sample.startDate,
                                                                 milliseconds: sample.quantity.doubleValue(for: HealthTypes.milliseconds)))
            }
        }
        try await readHeartbeats(span, into: &days)
        for sample in try await quantities(HKQuantityType(.respiratoryRate), span) {
            days[key(sample.startDate)]?.respiratoryRate.append(timed(sample, HealthTypes.bpm))
        }
        for sample in try await quantities(HKQuantityType(.oxygenSaturation), span) {
            days[key(sample.startDate)]?.oxygen.append(timed(sample, .percent(), scale: 100))
        }
        for sample in try await quantities(HKQuantityType(.appleSleepingWristTemperature), span) {
            days[key(sample.startDate)]?.wristTemperature.append(timed(sample, .degreeCelsius()))
        }
        for sample in try await quantities(HKQuantityType(.appleSleepingBreathingDisturbances), span) {
            days[key(sample.startDate)]?.breathingDisturbances.append(timed(sample, .count()))
        }
        for sample in try await quantities(HKQuantityType(.environmentalAudioExposure), span) {
            // Only the night matters, and a day of noise samples would be large.
            let day = key(sample.startDate), hour = ClockTime(sample.startDate, timeZone: days[day]?.timeZone ?? timeZone).minutes / 60
            guard hour >= 20 || hour < 11 else { continue }
            days[day]?.sound.append(timed(sample, .decibelAWeightedSoundPressureLevel()))
        }
    }

    /// Computes RMSSD from single heartbeats, where the watch stored them.
    private func readHeartbeats(_ span: DateInterval, into days: inout [DayKey: HealthDay]) async throws {
        let descriptor = HKSampleQueryDescriptor(predicates: [.heartbeatSeries(predicate(span))],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        for series in try await descriptor.result(for: store) {
            var beats: [Heartbeat] = []
            for try await beat in HKHeartbeatSeriesQueryDescriptor(series).results(for: store) {
                beats.append(Heartbeat(time: beat.timeIntervalSinceStart, precededByGap: beat.precededByGap))
            }
            guard let value = HeartbeatVariability.rmssd(beats) else { continue }
            days[key(series.startDate)]?.hrv.append(HRVSample(kind: .beatRMSSD, date: series.startDate, milliseconds: value))
        }
    }

    // MARK: Workouts

    private func readWorkouts(_ span: DateInterval, into days: inout [DayKey: HealthDay]) async throws {
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate(span))], sortDescriptors: [SortDescriptor(\.startDate)])
        for workout in try await descriptor.result(for: store) {
            days[key(workout.startDate)]?.workouts.append(await record(workout))
        }
    }

    private func record(_ workout: HKWorkout) async -> WorkoutRecord {
        let metadata = workout.metadata ?? [:]
        let heart = workout.statistics(for: HKQuantityType(.heartRate))
        let distance = [HKQuantityTypeIdentifier.distanceWalkingRunning, .distanceCycling, .distanceSwimming, .distanceRowing,
                        .distanceCrossCountrySkiing, .distanceDownhillSnowSports]
            .compactMap { workout.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }.max()
        let samples = (try? await quantities(HKQuantityType(.heartRate),
                                             DateInterval(start: workout.startDate, end: max(workout.startDate, workout.endDate)))) ?? []
        let peak = HeartAnchorEngine.peak(of: samples.map { TimedSample(start: $0.startDate, end: $0.endDate, value: $0.quantity.doubleValue(for: HealthTypes.bpm)) })
        return WorkoutRecord(
            id: workout.uuid, kind: HealthTypes.kind(workout.workoutActivityType),
            title: metadata[George.title] as? String ?? metadata[HKMetadataKeyWorkoutBrandName] as? String,
            start: workout.startDate, end: workout.endDate, activeParts: activeParts(of: workout),
            activeKcal: workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
            distanceMeters: distance,
            effort: await effort(of: workout, .workoutEffortScore), estimatedEffort: await effort(of: workout, .estimatedWorkoutEffortScore),
            averageHeartRate: heart?.averageQuantity()?.doubleValue(for: HealthTypes.bpm),
            maxHeartRate: heart?.maximumQuantity()?.doubleValue(for: HealthTypes.bpm), peakHeartRate: peak,
            sourceName: workout.sourceRevision.source.name,
            georgeSessionID: (metadata[George.session] as? String).flatMap(UUID.init(uuidString:)),
            georgeCompletedSets: (metadata[George.sets] as? NSNumber)?.intValue)
    }

    private func activeParts(of workout: HKWorkout) -> [DateInterval] {
        var parts: [DateInterval] = []
        var from: Date? = workout.startDate
        for event in (workout.workoutEvents ?? []).sorted(by: { $0.dateInterval.start < $1.dateInterval.start }) {
            let moment = event.dateInterval.start
            switch event.type {
            case .pause, .motionPaused:
                if let start = from, moment > start { parts.append(DateInterval(start: start, end: moment)) }
                from = nil
            case .resume, .motionResumed:
                if from == nil { from = moment }
            default: break
            }
        }
        if let start = from, workout.endDate > start { parts.append(DateInterval(start: start, end: workout.endDate)) }
        return parts
    }

    private func effort(of workout: HKWorkout, _ id: HKQuantityTypeIdentifier) async -> Double? {
        let related = HKQuery.predicateForWorkoutEffortSamplesRelated(workout: workout, activity: nil)
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: related)],
                                                 sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let value = try? await descriptor.result(for: store).first?.quantity.doubleValue(for: .appleEffortScore()),
              value > 0 else { return nil }
        return Stats.clamp(value, 1, 10)
    }

    // MARK: Mind, food, glucose

    private func readMind(_ span: DateInterval, into days: inout [DayKey: HealthDay]) async throws {
        for sample in try await categories(.mindfulSession, span) where sample.endDate > sample.startDate {
            days[key(sample.startDate)]?.mindful.append(DateInterval(start: sample.startDate, end: sample.endDate))
        }
        let moods = HKSampleQueryDescriptor(predicates: [.stateOfMind(predicate(span))], sortDescriptors: [SortDescriptor(\.startDate)])
        for sample in try await moods.result(for: store) {
            days[key(sample.startDate)]?.mood.append(TimedSample(start: sample.startDate, value: sample.valence))
        }
        for sample in try await quantities(HKQuantityType(.dietaryCaffeine), span) {
            days[key(sample.startDate)]?.caffeine.append(timed(sample, HealthTypes.milligrams))
        }
    }

    /// Minutes outside in bright light, for the hours after waking up.
    private func readDaylight(_ span: DateInterval, into days: inout [DayKey: HealthDay]) async throws {
        for sample in try await quantities(HKQuantityType(.timeInDaylight), span) {
            days[key(sample.startDate)]?.daylight.append(timed(sample, .minute()))
        }
    }

    private func readGlucose(_ span: DateInterval, into days: inout [DayKey: HealthDay]) async throws {
        var byDay: [DayKey: [TimedSample]] = [:]
        for sample in try await quantities(HKQuantityType(.bloodGlucose), span) {
            byDay[key(sample.startDate), default: []].append(timed(sample, HealthTypes.glucose))
        }
        for (day, samples) in byDay {
            let summary = Glucose.day(day, samples: samples, wokeUp: nil, firstFood: nil, now: Date(), timeZone: days[day]?.timeZone ?? timeZone)
            for (metric, value) in summary.metrics { days[day]?.totals[metric] = value }
        }
    }

    // MARK: Profile

    /// Birthday, sex and wheelchair use from Apple Health; height, weight and VO₂max as last measured.
    func profile(merging known: Profile) async -> Profile {
        var profile = known
        if let birth = try? store.dateOfBirthComponents(), let year = birth.year, let month = birth.month, let day = birth.day {
            profile.birthDay = DayKey(year: year, month: month, day: day)
        }
        switch (try? store.biologicalSex())?.biologicalSex {
        case .female?: profile.sex = .female
        case .male?: profile.sex = .male
        default: break
        }
        if let use = try? store.wheelchairUse().wheelchairUse, use != .notSet { profile.usesWheelchair = use == .yes }
        if let height = await latest(.height, .meterUnit(with: .centi)) { profile.heightCm = height }
        if let weight = await latest(.bodyMass, HealthTypes.kilograms) { profile.weightKg = weight }
        if let vo2 = await latest(.vo2Max, HealthTypes.vo2) { profile.vo2Max = vo2 }
        return profile
    }

    private func latest(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit) async -> Double? {
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id))],
                                                 sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
        return try? await descriptor.result(for: store).first?.quantity.doubleValue(for: unit)
    }

    /// The first day with heart rate, sleep, steps or a workout: how far back the history can go.
    func firstDay() async -> DayKey? {
        var dates: [Date] = []
        for id in [HKQuantityTypeIdentifier.stepCount, .heartRate, .restingHeartRate] {
            let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id))],
                                                     sortDescriptors: [SortDescriptor(\.startDate)], limit: 1)
            if let date = try? await descriptor.result(for: store).first?.startDate { dates.append(date) }
        }
        let sleep = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis))],
                                            sortDescriptors: [SortDescriptor(\.startDate)], limit: 1)
        if let date = try? await sleep.result(for: store).first?.startDate { dates.append(date) }
        // Hand-entered samples can carry absurd dates; Apple Health itself started in 2014.
        let earliest = DayKey(year: 2014, month: 6, day: 1)
        return dates.min().map { max(key($0), earliest) }
    }

    // MARK: Small query helpers

    private func collection(_ type: HKQuantityType, _ options: HKStatisticsOptions, _ span: DateInterval,
                            every interval: DateComponents, and extra: NSPredicate? = nil) async throws -> [HKStatistics] {
        let time = HKQuery.predicateForSamples(withStart: span.start, end: span.end)
        let filter = extra.map { NSCompoundPredicate(andPredicateWithSubpredicates: [time, $0]) } ?? time
        let descriptor = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: type, predicate: filter),
                                                               options: options, anchorDate: span.start, intervalComponents: interval)
        return try await descriptor.result(for: store).statistics()
    }

    private func quantities(_ type: HKQuantityType, _ span: DateInterval) async throws -> [HKQuantitySample] {
        try await HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: predicate(span))],
                                          sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
    }

    private func categories(_ id: HKCategoryTypeIdentifier, _ span: DateInterval) async throws -> [HKCategorySample] {
        try await HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(id), predicate: predicate(span))],
                                          sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
    }

    private func timed(_ sample: HKQuantitySample, _ unit: HKUnit, scale: Double = 1) -> TimedSample {
        TimedSample(start: sample.startDate, end: sample.endDate, value: sample.quantity.doubleValue(for: unit) * scale)
    }
}
#endif
