import Foundation

public extension HealthPart {
    /// What Sleep, Recovery, Strain, Stress and Energy are made of. Read first when somebody has just woken up, and the only parts the
    /// watch reads.
    static let night: Set<HealthPart> = [
        .sleep, .heartRate, .motion, .steps, .effort, .restingHeartRate, .hrv(.sdnn), .hrv(.beatRMSSD), .hrv(.nativeRMSSD),
        .respiratoryRate, .oxygen, .wristTemperature, .breathingDisturbances, .workouts, .workoutDetails, .mindful,
        .total(.steps), .total(.activeEnergy), .total(.basalEnergy), .total(.exerciseMinutes),
    ]
}

public extension HealthDay {
    /// The day as the iPhone knew it, with what the watch has recorded itself. Minutes the iPhone knows stay as they are, holes are filled;
    /// of two day totals the larger one is the newer one. Sleep is left to `[HealthDay].filled`.
    func filled(from own: HealthDay) -> HealthDay {
        var day = self
        func track(_ path: WritableKeyPath<HealthDay, MinuteTrack>) {
            var minutes = self[keyPath: path]
            for minute in 0..<minutes.count where minutes[minute] == nil { minutes[minute] = own[keyPath: path][minute] }
            day[keyPath: path] = minutes
        }
        func list<Item: Hashable>(_ path: WritableKeyPath<HealthDay, [Item]>, by time: (Item) -> Date) {
            var seen: Set<Item> = []
            day[keyPath: path] = (self[keyPath: path] + own[keyPath: path]).filter { seen.insert($0).inserted }.sorted { time($0) < time($1) }
        }
        track(\.heartRate)
        track(\.motion)
        track(\.steps)
        track(\.effort)
        list(\.hrv) { $0.date }
        list(\.respiratoryRate) { $0.start }
        list(\.oxygen) { $0.start }
        list(\.wristTemperature) { $0.start }
        list(\.breathingDisturbances) { $0.start }
        list(\.mindful) { $0.start }
        let known = Set(workouts.map(\.id))
        day.workouts = (workouts + own.workouts.filter { !known.contains($0.id) }).sorted { $0.start < $1.start }
        for (metric, value) in own.totals { day.totals[metric] = Swift.max(day.totals[metric] ?? value, value) }
        if let resting = own.restingHeartRate {
            day.restingHeartRate = resting
            day.totals[.restingHeartRate] = resting
        }
        return day
    }

    /// Read again without anything new.
    func saysTheSame(as other: HealthDay) -> Bool {
        var (one, two) = (self, other)
        (one.readAt, two.readAt) = (nil, nil)
        return one == two
    }

    /// Without the minutes: nights and usual values don't need them, and three months of them would be most of a message to the watch.
    var withoutMinutes: HealthDay {
        var day = self
        (day.heartRate, day.motion, day.steps, day.effort) = (MinuteTrack(count: 0), MinuteTrack(count: 0), MinuteTrack(count: 0), MinuteTrack(count: 0))
        return day
    }

    /// Empty minutes again, so that the day has its length.
    var withEmptyMinutes: HealthDay {
        var day = self
        let count = self.day.minuteCount(in: timeZone)
        (day.heartRate, day.motion, day.steps, day.effort) = (MinuteTrack(count: count), MinuteTrack(count: count), MinuteTrack(count: count), MinuteTrack(count: count))
        return day
    }
}

public extension [HealthDay] {
    /// The iPhone's days with what the watch has recorded itself. Per day and source, sleep comes from the one that knows more of it: Apple
    /// scores a night again when it is over, and both versions of it at once would be counted twice.
    func filled(from own: [HealthDay]) -> [HealthDay] {
        func asleep(_ sleep: [SleepSegmentRecord]) -> Double {
            sleep.filter { $0.stage != .awake && $0.stage != .inBed && $0.end > $0.start }.map { DateInterval(start: $0.start, end: $0.end) }.coveredMinutes
        }
        var result = Dictionary(map { ($0.day, $0) }) { _, new in new }
        for day in own {
            var filled = result[day.day]?.filled(from: day) ?? day
            let known = Dictionary(grouping: result[day.day]?.sleep ?? [], by: \.sourceID)
            let sleep = known.merging(Dictionary(grouping: day.sleep, by: \.sourceID)) { asleep($1) >= asleep($0) - 10 ? $1 : $0 }
            filled.sleep = sleep.values.flatMap { $0 }.sorted { ($0.start, $0.end, $0.sourceID) < ($1.start, $1.end, $1.sourceID) }
            result[day.day] = filled
        }
        return result.values.sorted { $0.day < $1.day }
    }

    /// The newest sleep an Apple Watch has recorded: its name in this Apple Health.
    var watchSleep: SleepSegmentRecord? {
        lazy.flatMap(\.sleep).filter(\.isFromAppleWatch).max { $0.start < $1.start }
    }

    /// On the watch itself its sleep can have another name than on the iPhone. A night with two names would count as recorded by two devices.
    func named(like known: SleepSegmentRecord?) -> [HealthDay] {
        guard let known else { return self }
        return map { day in
            var day = day
            for index in day.sleep.indices where day.sleep[index].isFromAppleWatch {
                (day.sleep[index].sourceID, day.sleep[index].sourceName, day.sleep[index].productType) = (known.sourceID, known.sourceName, known.productType)
            }
            return day
        }
    }
}

private extension SleepSegmentRecord {
    /// Recorded by Apple itself. Apps on the watch write under their own name.
    var isFromAppleWatch: Bool { sourceID.hasPrefix("com.apple.health") && productType?.hasPrefix("Watch") != false }
}
