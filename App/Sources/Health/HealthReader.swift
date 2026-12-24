#if os(iOS) || os(watchOS)
import Foundation
import HealthKit
import HeraCore

/// What reading a stretch of days gave.
struct HealthStretch: Sendable {
    var days: [HealthDay] = []
    /// Parts that couldn't be read, and why. In `days` they are empty, which doesn't mean that there is nothing.
    var missing: [HealthPart: String] = [:]
    /// The types these parts come from.
    var missingTypes: Set<String> = []
    /// Parts nobody asked for this time. Empty in `days` too.
    var skipped: Set<HealthPart> = []
    /// False when so much failed that something bigger must be wrong.
    var isUsable = true
    /// Apple Health can't be read while the device is locked.
    var isLocked = false
}

/// Turns Apple Health into `HealthDay`s. Reads a stretch of days with one query per type, so years of history stay quick.
/// Nothing here decides anything about scores, and nothing is written. The watch reads the night with it too.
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

    private typealias Days = [DayKey: HealthDay]

    /// One question to Apple Health. When it fails, only its own parts of the days are missing.
    private struct Query {
        let parts: [HealthPart]
        let type: HKSampleType
        let run: (inout Days) async throws -> Void

        init(_ parts: HealthPart..., type: HKSampleType, run: @escaping (inout Days) async throws -> Void) {
            self.parts = parts
            self.type = type
            self.run = run
        }
    }

    /// All days from `first` to `last`.
    /// - Parameters:
    ///   - known: time zones of days that were read before, one day on each side included. They stay as they were.
    ///   - scope: only what brings one of these parts. nil = everything.
    func read(_ first: DayKey, _ last: DayKey, known: [DayKey: TimeZone], scope: Set<HealthPart>? = nil) async -> HealthStretch {
        var reader = self
        let spans = DaySpans(from: first, to: last, known: known, today: DayKey(Date(), timeZone: timeZone), current: timeZone)
        reader.spans = spans
        return await reader.read(spans, scope)
    }

    private func read(_ spans: DaySpans, _ scope: Set<HealthPart>?) async -> HealthStretch {
        var result = HealthStretch()
        guard let span = spans.interval else { return result }
        var days = Dictionary(uniqueKeysWithValues: spans.spans.map {
            ($0.day, HealthDay(day: $0.day, timeZoneID: $0.timeZone.identifier, minuteCount: $0.minuteCount))
        })
        let all = totals(span, spans) + minutes(span) + nights(span) + moments(span)
        let queries = all.filter { query in scope.map { !$0.isDisjoint(with: query.parts) } ?? true }
        result.skipped = Set(all.flatMap(\.parts)).subtracting(queries.flatMap(\.parts))
        var open = queries
        for attempt in 0..<2 where !open.isEmpty {
            // Apple Health sometimes restarts in between. A moment later it answers again.
            if attempt > 0 { try? await Task.sleep(for: .seconds(1)) }
            var failed: [Query] = []
            result.missing = [:]
            for query in open {
                guard !Task.isCancelled else { return result }
                do { try await query.run(&days) } catch {
                    switch (error as? HKError)?.code {
                    case .errorDatabaseInaccessible?:
                        result.isLocked = true
                        return result
                    // The person was never asked about this type, for example after an update. Then there is nothing to read.
                    case .errorAuthorizationNotDetermined?, .errorNoData?: break
                    default:
                        failed.append(query)
                        for part in query.parts { result.missing[part] = error.localizedDescription }
                    }
                }
            }
            guard attempt == 0 else { open = failed; break }
            // In their order: what is made from another part comes after it.
            let again = Set(failed.flatMap(\.parts)).withDependents
            open = queries.filter { query in query.parts.contains { again.contains($0) } }
        }
        result.missingTypes = Set(open.map(\.type.identifier))
        result.isUsable = open.count * 2 < queries.count
        let now = Date()
        result.days = spans.spans.compactMap { span in
            var day = days[span.day]
            day?.readAt = now
            return day
        }
        return result
    }

    private func predicate(_ span: DateInterval) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: span.start, end: span.end, options: .strictStartDate)
    }

    private func key(_ date: Date) -> DayKey { spans?.day(of: date) ?? DayKey(date, timeZone: timeZone) }

    // MARK: Day totals

    private func totals(_ span: DateInterval, _ spans: DaySpans) -> [Query] {
        var queries = HealthTypes.daily.filter(\.isReadable).map { item in
            Query(.total(item.metric), type: item.type) { days in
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
        }
        queries += [
            Query(.restingHeartRate, type: HKQuantityType(.restingHeartRate)) { days in
                for statistics in try await daily(HKQuantityType(.restingHeartRate), .mostRecent, spans) {
                    guard let value = statistics.mostRecentQuantity()?.doubleValue(for: HealthTypes.bpm) else { continue }
                    days[key(statistics.startDate)]?.restingHeartRate = value
                    days[key(statistics.startDate)]?.totals[.restingHeartRate] = value
                }
            },
            Query(.total(.standHours), type: HKCategoryType(.appleStandHour)) { days in
                for sample in try await categories(.appleStandHour, span) where sample.value == HKCategoryValueAppleStandHour.stood.rawValue {
                    days[key(sample.startDate)]?.totals[.standHours, default: 0] += 1
                }
            },
        ]
        return queries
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

    private func minutes(_ span: DateInterval) -> [Query] {
        let heart = HKQuantityType(.heartRate), minute = DateComponents(minute: 1)
        return [
            Query(.heartRate, type: heart) { days in
                for statistics in try await collection(heart, .discreteAverage, span, every: minute) {
                    guard let value = statistics.averageQuantity()?.doubleValue(for: HealthTypes.bpm) else { continue }
                    set(\.heartRate, value, at: statistics.startDate, in: &days)
                }
            },
            // The watch marks each reading as "moving" or "still". Two small queries are far cheaper than loading every sample.
            Query(.motion, type: heart) { days in
                for (context, value) in [(HKHeartRateMotionContext.sedentary, 0.0), (.active, 1.0)] {
                    let marked = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyHeartRateMotionContext,
                                                             allowedValues: [NSNumber(value: context.rawValue)])
                    for statistics in try await collection(heart, .discreteAverage, span, every: minute, and: marked)
                    where statistics.averageQuantity() != nil {
                        set(\.motion, value, at: statistics.startDate, in: &days)
                    }
                }
            },
            Query(.steps, type: HKQuantityType(.stepCount)) { days in
                for statistics in try await collection(HKQuantityType(.stepCount), .cumulativeSum, span, every: minute) {
                    guard let value = statistics.sumQuantity()?.doubleValue(for: .count()), value > 0 else { continue }
                    set(\.steps, value, at: statistics.startDate, in: &days)
                }
            },
            Query(.effort, type: HKQuantityType(.physicalEffort)) { days in
                for statistics in try await collection(HKQuantityType(.physicalEffort), .discreteAverage, span, every: minute) {
                    guard let value = statistics.averageQuantity()?.doubleValue(for: HealthTypes.met) else { continue }
                    set(\.effort, value, at: statistics.startDate, in: &days)
                }
            },
        ]
    }

    private func set(_ track: WritableKeyPath<HealthDay, MinuteTrack>, _ value: Double, at date: Date, in days: inout Days) {
        let day = key(date)
        guard let minute = days[day]?.minute(of: date) else { return }
        days[day]?[keyPath: track][minute] = value
    }

    // MARK: Sleep and night values

    private func nights(_ span: DateInterval) -> [Query] {
        var queries = [
            Query(.sleep, type: HKCategoryType(.sleepAnalysis)) { days in
                for sample in try await categories(.sleepAnalysis, span) {
                    guard let stage = HealthTypes.stage(sample.value), sample.endDate > sample.startDate else { continue }
                    let source = sample.sourceRevision.source
                    days[key(sample.startDate)]?.sleep.append(SleepSegmentRecord(
                        start: sample.startDate, end: sample.endDate, stage: stage, sourceID: source.bundleIdentifier,
                        sourceName: source.name, productType: sample.sourceRevision.productType))
                }
            },
            Query(.hrv(.sdnn), type: HKQuantityType(.heartRateVariabilitySDNN)) { days in
                for sample in try await quantities(.heartRateVariabilitySDNN, HealthTypes.milliseconds, span) {
                    days[key(sample.start)]?.hrv.append(HRVSample(kind: .sdnn, date: sample.start, milliseconds: sample.value))
                }
            },
            Query(.hrv(.beatRMSSD), type: HKSeriesType.heartbeat()) { days in
                for sample in try await heartbeats(span) { days[key(sample.date)]?.hrv.append(sample) }
            },
            samples(.respiratoryRate, \.respiratoryRate, .respiratoryRate, HealthTypes.bpm, span),
            samples(.oxygen, \.oxygen, .oxygenSaturation, .percent(), scale: 100, span),
            samples(.wristTemperature, \.wristTemperature, .appleSleepingWristTemperature, .degreeCelsius(), span),
            samples(.breathingDisturbances, \.breathingDisturbances, .appleSleepingBreathingDisturbances, .count(), span),
            Query(.sound, type: HKQuantityType(.environmentalAudioExposure)) { days in
                for sample in try await quantities(.environmentalAudioExposure, .decibelAWeightedSoundPressureLevel(), span) {
                    // Only the night matters, and a day of noise samples would be large.
                    let day = key(sample.start), hour = ClockTime(sample.start, timeZone: days[day]?.timeZone ?? timeZone).minutes / 60
                    guard hour >= 20 || hour < 11 else { continue }
                    days[day]?.sound.append(sample)
                }
            },
        ]
        if let native = HealthTypes.nativeRMSSD {
            queries.append(Query(.hrv(.nativeRMSSD), type: native) { days in
                for sample in try await quantities(HKQuantityTypeIdentifier(rawValue: native.identifier), HealthTypes.milliseconds, span) {
                    days[key(sample.start)]?.hrv.append(HRVSample(kind: .nativeRMSSD, date: sample.start, milliseconds: sample.value))
                }
            })
        }
        return queries
    }

    /// Samples that are kept as they are.
    private func samples(_ part: HealthPart, _ list: WritableKeyPath<HealthDay, [TimedSample]>, _ id: HKQuantityTypeIdentifier, _ unit: HKUnit,
                         scale: Double = 1, _ span: DateInterval) -> Query {
        Query(part, type: HKQuantityType(id)) { days in
            for sample in try await quantities(id, unit, scale: scale, span) { days[key(sample.start)]?[keyPath: list].append(sample) }
        }
    }

    /// Computes RMSSD from single heartbeats, where the watch stored them.
    private func heartbeats(_ span: DateInterval) async throws -> [HRVSample] {
        let descriptor = HKSampleQueryDescriptor(predicates: [.heartbeatSeries(predicate(span))],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        var result: [HRVSample] = []
        for series in try await descriptor.result(for: store) {
            var beats: [Heartbeat] = []
            for try await beat in HKHeartbeatSeriesQueryDescriptor(series).results(for: store) {
                beats.append(Heartbeat(time: beat.timeIntervalSinceStart, precededByGap: beat.precededByGap))
            }
            guard let value = HeartbeatVariability.rmssd(beats) else { continue }
            result.append(HRVSample(kind: .beatRMSSD, date: series.startDate, milliseconds: value))
        }
        return result
    }

    // MARK: Workouts, mind, food

    /// The workouts of a stretch, handed from the question for them to the one for their details.
    private final class FoundWorkouts { var all: [HKWorkout] = [] }

    private func moments(_ span: DateInterval) -> [Query] {
        let found = FoundWorkouts()
        return [
            Query(.workouts, type: HKObjectType.workoutType()) { days in
                let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate(span))], sortDescriptors: [SortDescriptor(\.startDate)])
                found.all = try await descriptor.result(for: store)
                for workout in found.all { days[key(workout.startDate)]?.workouts.append(record(workout)) }
            },
            // On its own: when this fails, the workouts are still there and keep what was known about them.
            Query(.workoutDetails, type: HKQuantityType(.workoutEffortScore)) { days in
                for workout in found.all {
                    let day = key(workout.startDate)
                    guard let index = days[day]?.workouts.firstIndex(where: { $0.id == workout.uuid }) else { continue }
                    let rated = try await effort(of: workout, .workoutEffortScore), estimated = try await effort(of: workout, .estimatedWorkoutEffortScore)
                    let peak = HeartAnchorEngine.peak(of: try await ifAsked { try await heartRates(during: workout) })
                    days[day]?.workouts[index].effort = rated
                    days[day]?.workouts[index].estimatedEffort = estimated
                    days[day]?.workouts[index].peakHeartRate = peak
                }
            },
            Query(.mindful, type: HKCategoryType(.mindfulSession)) { days in
                for sample in try await categories(.mindfulSession, span) where sample.endDate > sample.startDate {
                    days[key(sample.startDate)]?.mindful.append(DateInterval(start: sample.startDate, end: sample.endDate))
                }
            },
            Query(.mood, type: HKObjectType.stateOfMindType()) { days in
                let moods = HKSampleQueryDescriptor(predicates: [.stateOfMind(predicate(span))], sortDescriptors: [SortDescriptor(\.startDate)])
                for sample in try await moods.result(for: store) {
                    days[key(sample.startDate)]?.mood.append(TimedSample(start: sample.startDate, value: sample.valence))
                }
            },
            samples(.caffeine, \.caffeine, .dietaryCaffeine, HealthTypes.milligrams, span),
            // Minutes outside in bright light, for the hours after waking up.
            samples(.daylight, \.daylight, .timeInDaylight, .minute(), span),
            // After the sleep: the fasting value needs the end of the night.
            Query(.total(.glucoseAverage), .total(.glucoseVariability), .total(.glucoseInRange), .total(.glucoseFasting), type: HKQuantityType(.bloodGlucose)) { days in
                let samples = try await quantities(.bloodGlucose, HealthTypes.glucose, span)
                guard !samples.isEmpty else { return }
                // Without the permission for food the fasting value only looks at the hour after waking up. When the question fails, it
                // isn't known whether somebody has eaten, so all of this is asked again.
                let evening = DateInterval(start: span.start.addingTimeInterval(-43_200), end: span.end)
                let meals = try await ifAsked { try await quantities(.dietaryEnergyConsumed, .kilocalorie(), evening) }.filter { $0.value > 0 }.map(\.start)
                let before = try await ifAsked { try await eveningSleep(before: span.start) }
                let sleep = days.values.flatMap(\.sleep) + before
                for (day, samples) in Dictionary(grouping: samples, by: { key($0.start) }) {
                    let summary = Glucose.day(day, samples: samples, sleep: sleep, meals: meals, now: Date(), timeZone: days[day]?.timeZone ?? timeZone)
                    // A first try without the night may have found something else.
                    days[day]?.totals[.glucoseFasting] = nil
                    for (metric, value) in summary.metrics { days[day]?.totals[metric] = value }
                }
            },
        ]
    }

    private func record(_ workout: HKWorkout) -> WorkoutRecord {
        let metadata = workout.metadata ?? [:]
        let heart = workout.statistics(for: HKQuantityType(.heartRate))
        let distance = [HKQuantityTypeIdentifier.distanceWalkingRunning, .distanceCycling, .distanceSwimming, .distanceRowing,
                        .distanceCrossCountrySkiing, .distanceDownhillSnowSports]
            .compactMap { workout.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }.max()
        return WorkoutRecord(
            id: workout.uuid, kind: HealthTypes.kind(workout.workoutActivityType),
            title: metadata[George.title] as? String ?? metadata[HKMetadataKeyWorkoutBrandName] as? String,
            start: workout.startDate, end: workout.endDate, activeParts: activeParts(of: workout),
            activeKcal: workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
            distanceMeters: distance,
            averageHeartRate: heart?.averageQuantity()?.doubleValue(for: HealthTypes.bpm),
            maxHeartRate: heart?.maximumQuantity()?.doubleValue(for: HealthTypes.bpm),
            sourceName: workout.sourceRevision.source.name,
            georgeSessionID: (metadata[George.session] as? String).flatMap(UUID.init(uuidString:)),
            georgeCompletedSets: (metadata[George.sets] as? NSNumber)?.intValue)
    }

    /// Single readings. Some months later Apple Health packs all readings of a workout into one sample that only shows their average,
    /// so they have to be taken out one by one.
    private func heartRates(during workout: HKWorkout) async throws -> [TimedSample] {
        let heart = HKQuantityType(.heartRate), span = DateInterval(start: workout.startDate, end: max(workout.startDate, workout.endDate))
        let predicate = HKSamplePredicate.quantitySample(type: heart, predicate: HKQuery.predicateForSamples(withStart: span.start, end: span.end))
        let samples = try await HKSampleQueryDescriptor(predicates: [predicate], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        guard samples.contains(where: { $0.count > 1 }) else { return samples.map { timed($0, HealthTypes.bpm) } }
        var readings: [TimedSample] = []
        for try await reading in HKQuantitySeriesSampleQueryDescriptor(predicate: predicate, options: .orderByQuantitySampleStartDate).results(for: store)
        where span.contains(reading.dateInterval.start) {
            readings.append(TimedSample(start: reading.dateInterval.start, end: reading.dateInterval.end, value: reading.quantity.doubleValue(for: HealthTypes.bpm)))
        }
        return readings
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

    private func effort(of workout: HKWorkout, _ id: HKQuantityTypeIdentifier) async throws -> Double? {
        let related = HKQuery.predicateForWorkoutEffortSamplesRelated(workout: workout, activity: nil)
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: related)],
                                                 sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let value = try await ifAsked({ try await descriptor.result(for: store) }).first?.quantity.doubleValue(for: .appleEffortScore()),
              value > 0 else { return nil }
        return Stats.clamp(value, 1, 10)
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

    /// The oldest day of every kind of data that has any.
    func oldest(_ kinds: [HKSampleType]) async -> [String: DayKey] {
        // Hand-entered samples can carry absurd dates; Apple Health itself started in 2014.
        let earliest = DayKey(year: 2014, month: 6, day: 1)
        var result: [String: DayKey] = [:]
        for type in kinds {
            let descriptor = HKSampleQueryDescriptor(predicates: [.sample(type: type)], sortDescriptors: [SortDescriptor(\.startDate)], limit: 1)
            guard let date = try? await descriptor.result(for: store).first?.startDate else { continue }
            result[type.identifier] = max(key(date), earliest)
        }
        return result
    }

    // MARK: Small query helpers

    /// Nothing when the person was never asked about this type. Other failures stay failures.
    private func ifAsked<Value>(_ read: () async throws -> [Value]) async throws -> [Value] {
        do { return try await read() } catch let error as HKError where error.code == .errorAuthorizationNotDetermined || error.code == .errorNoData { return [] }
    }

    private func collection(_ type: HKQuantityType, _ options: HKStatisticsOptions, _ span: DateInterval,
                            every interval: DateComponents, and extra: NSPredicate? = nil) async throws -> [HKStatistics] {
        let time = HKQuery.predicateForSamples(withStart: span.start, end: span.end)
        let filter = extra.map { NSCompoundPredicate(andPredicateWithSubpredicates: [time, $0]) } ?? time
        let descriptor = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: type, predicate: filter),
                                                               options: options, anchorDate: span.start, intervalComponents: interval)
        return try await descriptor.result(for: store).statistics()
    }

    private func quantities(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, scale: Double = 1, _ span: DateInterval) async throws -> [TimedSample] {
        let type = HKQuantityType(id)
        guard type.is(compatibleWith: unit) else { return [] }
        return try await HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: predicate(span))],
                                                 sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store).map { timed($0, unit, scale: scale) }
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
