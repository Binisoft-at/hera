import Foundation
import HeraBase
import SerenaCore
import Testing
@testable import HeraSleep

/// Serena's rules for nights that aren't simple: several devices, only time in bed, entered times, another rhythm. Each on some
/// weeks of nights, because the usual times, the need and the debt come from the nights before.
@Suite("Same rules as Serena")
struct SleepRulesTests {
    typealias F = SleepFixture
    private let evening = F.at(F.last, "20:00")

    /// Hera's nights, after they were compared with Serena's.
    private func both(_ records: [SleepSegmentRecord], notes: [DayKey: SleepNote] = [:], serena: SerenaSettings = SerenaSettings(),
                      hera: SleepSettings = SleepSettings(), location: SourceLocation = #_sourceLocation) throws -> [DayKey: SleepNight] {
        let other = F.serena(records, logs: F.logs(notes), settings: serena, now: evening)
        let nights = SleepEngine.analyse(days: F.days(records), notes: notes, profile: Profile(), settings: hera, timeZone: F.vienna)
        try F.compare(nights, other, location: location)
        let aside = SleepEngine.aside(days: F.days(records), settings: hera, timeZone: F.vienna)
        let inBedOnly = aside.inBedOnly.filter { nights[$0.key] == nil }
        #expect(Set(inBedOnly.keys.map(\.text)) == Set(other.inBedOnly.keys), sourceLocation: location)
        for (day, night) in inBedOnly {
            let same = other.inBedOnly[day.text]
            #expect(night.start == same?.start && night.end == same?.end && night.sourceName == same?.source.displayName, sourceLocation: location)
        }
        return nights
    }

    /// One block from another source over the same night, moved by some minutes on both ends.
    private func block(_ night: [SleepSegmentRecord], _ stage: SleepStageKind, _ source: SleepSource, from: Double = 0, to: Double = 0) -> SleepSegmentRecord {
        F.record(night[0].start + from * 60, night[night.count - 1].end + to * 60, stage, source)
    }

    // MARK: Which device counts

    @Test func aWatchWithAnEmptyBattery() throws {
        // Every fifth night the watch gives up. After four hours of 7.5 it knows too little, after six it still counts.
        var records: [SleepSegmentRecord] = [], empty: Set<DayKey> = [], short: Set<DayKey> = []
        for offset in 0..<28 {
            let day = F.last - offset, night = F.night(day)
            let hours = offset % 10 == 0 ? 4.0 : offset % 5 == 0 ? 6 : 24
            if hours == 4 { empty.insert(day) } else if hours == 6 { short.insert(day) }
            let stop = night[0].start + hours * 3_600
            records += night.filter { $0.start < stop }.map { F.record($0.start, min($0.end, stop), $0.stage) }
            records.append(block(night, .unspecified, F.ring))
        }
        let nights = try both(records)
        #expect(nights.count == 28 && empty.count == 3 && short.count == 3)
        for (day, night) in nights {
            #expect(night.sourceName == (empty.contains(day) ? "Oura" : "Apple Watch"), "\(day)")
            #expect(night.otherSourceNames == [empty.contains(day) ? "Apple Watch" : "Oura"])
            #expect((night.stages == nil) == empty.contains(day))
        }
        // The own first choice comes before the watch, but it doesn't make an empty record a night either.
        let mine = SleepSettings(sourcePriority: [F.ring.id]), hers = with { $0.sourcePriority = [F.ring.id] }
        #expect(try both(records, serena: hers, hera: mine).values.allSatisfy { $0.sourceName == "Oura" })
        let watch = SleepSettings(sourcePriority: [F.watch.id]), herWatch = with { $0.sourcePriority = [F.watch.id] }
        #expect(try both(records, serena: herWatch, hera: watch)[F.last]?.sourceName == "Oura")
        // Without the ring only the watch is left.
        let ignoring = SleepSettings(ignoredSources: [F.ring.id]), hersIgnoring = with { $0.ignoredSources = [F.ring.id] }
        let alone = try both(records, serena: hersIgnoring, hera: ignoring)
        #expect(alone[F.last]?.sourceName == "Apple Watch" && (alone[F.last]?.asleepMinutes ?? 0) < 300)
    }

    @Test func aNightInTwoPartsFromTwoDevices() throws {
        var records = F.nights(20, endingOn: F.last - 1)
        // The watch charges after three o'clock. Two hours later the ring sees the second sleep.
        let first = F.record(F.at(F.last - 1, "23:00"), F.at(F.last, "03:00"), .core)
        let second = F.record(F.at(F.last, "05:00"), F.at(F.last, "07:30"), .unspecified, F.ring)
        records += [first, second]
        let night = try #require(both(records)[F.last])
        #expect(night.asleepMinutes == 390 && night.sourceName == "Apple Watch" && night.otherSourceNames == ["Oura"])
        #expect(night.awakeMinutes == 120 && night.awakenings == 1 && night.wokeUp == second.end)
    }

    @Test func appleDevicesNeverShowTheirOwner() throws {
        let records = F.nights(5).map { record in
            SleepSegmentRecord(start: record.start, end: record.end, stage: record.stage, sourceID: record.sourceID,
                               sourceName: "Watch von Anna", productType: "Watch7,3")
        }
        #expect(try both(records).values.allSatisfy { $0.sourceName == "Apple Watch" })
        #expect(SleepRecorder.all(in: F.days(records)) == [SleepRecorder(id: F.watch.id, name: "Apple Watch")])
    }

    @Test func theSettingsTellTwoWatchesApart() {
        func record(_ id: String, _ name: String, _ product: String?) -> SleepSegmentRecord {
            SleepSegmentRecord(start: F.at(F.last, "01:00"), end: F.at(F.last, "02:00"), stage: .core, sourceID: id, sourceName: name, productType: product)
        }
        let records = [record("com.apple.health.1", "Alte Watch", "Watch6,1"), record("com.apple.health.2", "Neue Watch", "Watch7,3"),
                       record(F.ring.id, "Oura", nil), record("com.apple.health.3", "Annas iPhone", "iPhone17,1")]
        #expect(SleepRecorder.all(in: F.days(records)).map(\.name) == ["Apple Watch (Alte Watch)", "Apple Watch (Neue Watch)", "Oura", "iPhone"])
        #expect(SleepRecorder.all(in: []).isEmpty)
    }

    // MARK: Time in bed

    @Test func whoKnowsTheTimeInBed() throws {
        var records: [SleepSegmentRecord] = [], notes: [DayKey: SleepNote] = [:], expected: [DayKey: Double?] = [:]
        for offset in 0..<28 {
            let day = F.last - offset, night = F.night(day), start = night[0].start
            let phone = block(night, .inBed, F.phone, from: -40, to: 5)
            records += night
            switch offset % 7 {
            case 0:
                // The ring tracked the same sleep. It beats the entered time, and that one the iPhone.
                records += [phone, block(night, .inBed, F.ring, from: -25, to: 10)]
                notes[day] = SleepNote(lightsOut: start - 15 * 60)
                expected[day] = 25
            case 1:
                records.append(phone)
                notes[day] = SleepNote(lightsOut: start - 15 * 60)
                expected[day] = 15
            case 2:
                records.append(phone)
                expected[day] = 40
            case 3:
                // More than three hours before the sleep is a bedtime from the schedule and not lying awake.
                records.append(block(night, .inBed, F.phone, from: -200))
                expected[day] = .some(nil)
            case 4:
                records += [phone, block(night, .inBed, F.app, from: -185)]
                expected[day] = 40
            case 5:
                notes[day] = SleepNote(lightsOut: start - 200 * 60)
                expected[day] = .some(nil)
            default:
                expected[day] = .some(nil)
            }
        }
        let nights = try both(records, notes: notes)
        for (day, minutes) in expected { #expect(nights[day]?.latencyMinutes == minutes, "\(day)") }
        #expect(nights.values.contains { $0.usesNote } && nights.values.contains { !$0.usesNote })
    }

    @Test func onlyTimeInBedIsNoNight() throws {
        var records: [SleepSegmentRecord] = []
        var notes: [DayKey: SleepNote] = [:]
        for offset in 0..<21 {
            let day = F.last - offset, night = F.night(day)
            guard offset % 4 == 0 else { records += night; continue }
            records.append(block(night, .inBed, F.phone, from: -20))
            // On one of these mornings the person knows it better.
            if offset == 8 { notes[day] = SleepNote(lightsOut: night[0].start, wokeUp: night[night.count - 1].end) }
        }
        let nights = try both(records, notes: notes)
        #expect(nights.count == 16 && nights[F.last] == nil && nights[F.last - 8]?.sourceName == nil)
        // It is nothing for the need and the debt either: a missing night isn't a night without sleep.
        #expect(nights[F.last - 1]?.bank.nights.contains { $0.day == F.last - 4 } == false)
        let inBed = try #require(SleepEngine.aside(days: F.days(records), timeZone: F.vienna).inBedOnly[F.last])
        #expect(inBed.sourceName == "iPhone" && inBed.explanation.contains("no sleep score"))
        HeraLanguage.$forced.withValue(true) { #expect(inBed.explanation.contains("iPhone hat für diese Nacht nur die Zeit im Bett")) }
        #expect(try JSONDecoder().decode(SleepInBed.self, from: JSONEncoder().encode(inBed)) == inBed)
    }

    // MARK: Entered times

    @Test func anEnteredNapIsNotTheNight() throws {
        let records = F.nights(20, endingOn: F.last - 1)
        let nap = [F.last: SleepNote(lightsOut: F.at(F.last, "13:00"), wokeUp: F.at(F.last, "14:10"))]
        #expect(try both(records, notes: nap)[F.last] == nil)
        // The same times next to a recorded night change nothing about it.
        let night = try #require(both(F.nights(20), notes: nap)[F.last])
        #expect(!night.usesNote && night.latencyMinutes == nil)
        // A late riser's night that ends at half past eleven is a night.
        let late = [F.last: SleepNote(lightsOut: F.at(F.last, "03:00"), wokeUp: F.at(F.last, "11:30"))]
        #expect(try both(records, notes: late)[F.last]?.asleepMinutes == 510)
    }

    @Test func threeWeeksOfEnteredNights() throws {
        var notes: [DayKey: SleepNote] = [:]
        for offset in 0..<21 {
            let day = F.last - offset
            notes[day] = SleepNote(lightsOut: F.at(day - 1, "22:40"), fellAsleep: offset % 3 == 0 ? nil : F.at(day - 1, "23:00"),
                                   wokeUp: F.at(day, offset % 5 == 0 ? "07:30" : "06:40"), awakeMinutes: offset % 2 == 0 ? 25 : nil)
        }
        let nights = try both([], notes: notes)
        #expect(nights.count == 21)
        // Who enters 25 minutes awake doesn't say how often.
        let awake = try #require(nights[F.last - 2]), silent = try #require(nights[F.last - 1])
        #expect(awake.awakeMinutes == 25 && awake.awakenings == nil && awake.longestStretchMinutes == nil)
        #expect(silent.awakeMinutes == nil && silent.metrics[.awakeMinutes] == nil && silent.metrics[.awakenings] == nil)
        HeraLanguage.$forced.withValue(true) {
            #expect(awake.text(for: .continuity).value.hasSuffix("25m wach"))
            #expect(silent.text(for: .continuity).value.hasSuffix("Wachphasen nicht gemessen"))
        }
    }

    // MARK: Not measured

    @Test func oneBlockOfSleepDoesNotMeanSleepingThrough() throws {
        // Some apps write one block and nothing else. Every second night this one also knows the time in bed.
        var records: [SleepSegmentRecord] = []
        for offset in 0..<21 {
            let night = F.night(F.last - offset)
            records.append(block(night, .unspecified, F.app))
            if offset % 2 == 0 { records.append(block(night, .inBed, F.app, from: -90, to: 30)) }
        }
        let nights = try both(records)
        let inBed = try #require(nights[F.last]), alone = try #require(nights[F.last - 1])
        for night in [inBed, alone] {
            #expect(night.awakeMinutes == nil && night.awakenings == nil && night.longestStretchMinutes == nil)
            #expect(night.metrics[.awakeMinutes] == nil && night.metrics[.awakenings] == nil)
        }
        // Lying awake for two hours costs points, nobody knowing about breaks doesn't.
        #expect((inBed.quality(.continuity) ?? 100) < 70 && inBed.knowsTimeInBed)
        // With nothing around the sleep the part isn't rated, and nothing claims 100 percent of the time in bed.
        #expect(alone.quality(.continuity) == nil && !alone.knowsTimeInBed && alone.driver(.continuity)?.value == nil)
        #expect(alone.metrics[.sleepEfficiency] == nil && alone.metrics[.timeInBed] == nil && inBed.metrics[.sleepEfficiency] != nil)
        #expect(alone.score.state == .partial(missing: ["continuity", "depth"]) && inBed.score.state == .partial(missing: ["depth"]))
        // The parts that are left share its points: 40 for the duration and 25 for the timing.
        let left = (40 * (alone.quality(.duration) ?? 0) + 25 * (alone.quality(.timing) ?? 0)) / 65
        #expect(abs((alone.score.value ?? 0) - left) < 1.01)
        HeraLanguage.$forced.withValue(true) {
            #expect(inBed.text(for: .continuity).explanation.contains("hat niemand aufgezeichnet"))
            #expect(alone.text(for: .continuity).explanation.contains("ist nur dein Schlaf bekannt"))
        }
        // The usual watch does see breaks.
        #expect(try both(F.nights(5) + F.nights(1, endingOn: F.last - 5))[F.last]?.awakenings == 1)
    }

    // MARK: Timing

    @Test func bedtimeAndWakingUpBothCount() throws {
        // Two regular weeks before each night that is different: hours of sleep and the end of the night.
        func night(asleep: Double, wake: String) throws -> SleepNight {
            try #require(both(F.nights(16, endingOn: F.last - 1) + F.night(F.last, wake: wake, asleep: asleep))[F.last])
        }
        let german = { (night: SleepNight) in HeraLanguage.$forced.withValue(true) { night.text(for: .timing).explanation } }
        // The same as always.
        #expect(try night(asleep: 7.5, wake: "06:45").quality(.timing) == 100)
        // An hour and a half earlier to bed and up as usual costs nothing.
        let early = try night(asleep: 9, wake: "06:45")
        #expect(early.quality(.timing) == 100 && german(early).contains("kostet keine Punkte"))
        // Up to a quarter of an hour, waking up is still as usual.
        #expect(try night(asleep: 8.75, wake: "06:30").quality(.timing) == 100)
        // Only the end moved, the middle by 45 minutes and waking up by 90: 0.4 × 75 + 0.3 × 46, and 30 for the bedtime before the plan.
        let late = try night(asleep: 9, wake: "08:15")
        #expect(late.quality(.timing) == 74 && german(late).contains("1h 30m später aufgewacht"))
        // Earlier to bed and earlier up is another rhythm: 0.4 × 32 + 0.3 × 46 + 30.
        let shifted = try night(asleep: 7.5, wake: "05:15")
        #expect(shifted.quality(.timing) == 57 && german(shifted).contains("1h 30m früher als sonst"))
        #expect(late.timing.usualWake == 405 && late.timing.wakeShift == 90 && early.timing.wakeShift == 0)
    }

    @Test func thePlannedBedtimeIsTheThirdPart() throws {
        var mine = SleepSettings(), hers = SerenaSettings()
        for index in 0..<7 {
            mine.week[index].bedtime = ClockTime(minutes: 22 * 60 + 15)
            hers.schedule[index].bedtime = 22 * 60 + 15
        }
        let nights = try both(F.nights(20), serena: hers, hera: mine)
        // As usual, but 50 minutes after the plan: only the last three tenths lose points.
        let night = try #require(nights[F.last])
        #expect(night.timing.late == 50 && night.quality(.timing) == 95)
        HeraLanguage.$forced.withValue(true) { #expect(night.text(for: .timing).explanation.contains("nach deiner geplanten Zeit (22:15)")) }
    }

    // MARK: Age and everything together

    @Test(arguments: [4, 5, 29, 30, 49, 50, 64, 65, 110, 111])
    func theAgeSetsTheRanges(_ age: Int) throws {
        let demo = F.demo(nights: 21).records
        _ = try both(demo, serena: with { $0.birthYear = F.last.year - age }, hera: SleepSettings(ageForStageRanges: age))
    }

    /// What the guide gives as an example.
    @Test func theExampleInTheGuide() throws {
        let records = F.nights(16, endingOn: F.last - 1) { _ in 8 } + F.night(F.last, wake: "06:45", asleep: 7.5, awake: 15)
        let night = try #require(both(records)[F.last])
        #expect(night.need.totalMinutes == 480 && (94...96).contains(night.score.rounded ?? 0))
    }

    @Test(arguments: [1, 2, 3, 4] as [UInt64])
    func manyDevicesAndNotes(_ seed: UInt64) throws {
        var random = TestRandom(seed)
        func chance(_ share: Double) -> Bool { Bool.random(probability: share, using: &random) }
        func minutes(_ range: ClosedRange<Double>) -> TimeInterval { Double.random(in: range, using: &random).rounded() * 60 }
        var records: [SleepSegmentRecord] = [], notes: [DayKey: SleepNote] = [:]
        for offset in 0..<90 {
            let day = F.last - offset
            let start = F.at(day - 1, "21:30") + minutes(0...240), end = start + minutes(200...600)
            if chance(0.8) {
                var cursor = start
                let stop = chance(0.2) ? start + minutes(30...300) : end
                while cursor < stop {
                    let next = min(stop, cursor + minutes(1...60))
                    records.append(F.record(cursor, next, [.core, .core, .deep, .rem, .awake].randomElement(using: &random)!))
                    cursor = next + (chance(0.05) ? minutes(60...150) : 0)
                }
            }
            for source in [F.ring, F.app] where chance(0.4) {
                records.append(F.record(start + minutes(-20...60), end + minutes(-120...40), .unspecified, source))
                if chance(0.5) { records.append(F.record(start - minutes(0...220), end + minutes(0...220), .inBed, source)) }
            }
            if chance(0.4) { records.append(F.record(start - minutes(0...300), end + minutes(-30...60), .inBed, F.phone)) }
            if chance(0.3) {
                let up = end + minutes(-20...30)
                notes[day] = SleepNote(lightsOut: chance(0.9) ? start - minutes(0...220) : nil, fellAsleep: chance(0.3) ? start : nil,
                                       wokeUp: chance(0.9) ? up : nil, gotUp: chance(0.3) ? up + minutes(0...40) : nil,
                                       awakeMinutes: chance(0.3) ? minutes(0...60) / 60 : nil)
            } else if chance(0.1) {
                notes[day] = SleepNote(lightsOut: F.at(day, "13:00"), wokeUp: F.at(day, "13:00") + minutes(20...100))
            }
            if chance(0.15) { records.append(F.record(F.at(day, "13:30"), F.at(day, "13:30") + minutes(10...100), .unspecified, F.app)) }
        }
        let first = [F.watch, F.ring, F.app].randomElement(using: &random)!.id
        for (mine, hers) in [(SleepSettings(), SerenaSettings()),
                             (SleepSettings(sourcePriority: [first]), with { $0.sourcePriority = [first] }),
                             (SleepSettings(ignoredSources: [F.watch.id]), with { $0.ignoredSources = [F.watch.id] })] {
            #expect(try both(records, notes: notes, serena: hers, hera: mine).count > 50)
        }
    }

    private func with(_ change: (inout SerenaSettings) -> Void) -> SerenaSettings {
        var settings = SerenaSettings()
        change(&settings)
        return settings
    }
}
