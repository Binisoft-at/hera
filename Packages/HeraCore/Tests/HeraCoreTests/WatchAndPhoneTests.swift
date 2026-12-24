import Foundation
import HeraBase
import HeraBuddy
import HeraJournal
import HeraReadiness
import HeraSleep
import Testing
@testable import HeraCore

/// One morning, calculated twice: on the iPhone with its whole archive, and on the watch with the context of the evening before and what
/// it reads itself. `NightContextTests` do it for the plain person, these for somebody with everything: sister apps, journal, blood
/// pressure, a new sleep plan, and the nights in which the clock changes.
@Suite("The same morning on the watch and on the iPhone")
struct WatchAndPhoneTests {
    struct Morning: CustomTestStringConvertible, Sendable {
        var name: String, now: String, hoursBefore: Double, isFresh = false
        var testDescription: String { name }
    }

    static let zone = DemoWorldTests.zone
    static let mornings = [
        Morning(name: "An ordinary Tuesday", now: "2026-12-15T06:20:00Z", hoursBefore: 9),
        Morning(name: "Made at noon", now: "2026-12-15T06:20:00Z", hoursBefore: 18),
        Morning(name: "A new person with a suggested week", now: "2026-12-16T07:45:00Z", hoursBefore: 10, isFresh: true),
        Morning(name: "The clock goes back", now: "2026-10-25T08:30:00Z", hoursBefore: 11),
        Morning(name: "The clock goes forward", now: "2026-03-29T07:30:00Z", hoursBefore: 10),
        Morning(name: "In the afternoon after a night without contact", now: "2026-12-15T15:30:00Z", hoursBefore: 40),
    ]

    @Test("Sleep and recovery are equal to the last bit", arguments: mornings)
    func same(_ morning: Morning) async throws {
        let now = try #require(ISO8601DateFormatter().date(from: morning.now)), then = now.addingTimeInterval(-morning.hoursBefore * 3_600)
        let today = DayKey(now, timeZone: Self.zone), eve = DayKey(then, timeZone: Self.zone), world = DemoWorld(now: now, timeZone: Self.zone, count: 75)
        var inputs = DemoPersonTests.inputs(world, now: now)
        // Nobody has answered anything since the evening.
        inputs.checkIns = inputs.checkIns.filter { $0.key < eve }
        inputs.answers = inputs.answers.filter { $0.day < eve }
        if morning.isFresh {
            inputs.person.sleep.weekIsSuggested = true
            inputs.person.sleep.ageForStageRanges = 0
        }
        var before = inputs
        before.now = then

        let store = MemoryDayStore(days: world.health.days.filter { $0.day <= eve }.map { $0.recorded(until: then) }, files: world.files.filter { $0.day < eve.text })
        try await world.deliver(to: store)
        let calculator = DayCalculator(store: store)
        _ = try await calculator.run(from: nil, inputs: before)
        let made = try #require(try await calculator.nightContext(before, words: NightContext.Words(persona: .hera())))
        // Through the file, as on the way to the watch.
        let context = try JSONDecoder().decode(NightContext.self, from: JSONEncoder().encode(made))
        let range = context.daysToRead(now: now, timeZone: Self.zone)
        let watch = try #require(context.today(own: world.health.days.filter { range.contains($0.day) }, now: now, timeZone: Self.zone)).record

        await store.add(world.health.days)
        let phone = try #require(try await calculator.run(from: eve, inputs: inputs).records.last)
        #expect(watch.day == today && phone.day == today)
        for kind in [ScoreKind.sleep, .recovery] {
            let own = watch.result(kind), theirs = phone.result(kind)
            #expect(own.value != nil && own.value?.bitPattern == theirs.value?.bitPattern, "\(kind): \(own.value ?? -1) and \(theirs.value ?? -1)")
            #expect(own.drivers.map(\.effect.bitPattern) == theirs.drivers.map(\.effect.bitPattern) && own.state == theirs.state && own.confidence == theirs.confidence)
        }
        #expect(watch.night == phone.night && watch.recovery == phone.recovery)
        #expect(watch.target == phone.target)
        // The words of the context are the watch's own, but nothing of the journal, tasks or spending goes along.
        #expect(context.memories.allSatisfy { $0.journal.isEmpty } && context.parts.facts.values.allSatisfy { $0.spending.isEmpty && $0.tasksDone == nil })
    }
}

private extension HealthDay {
    /// What Apple Health held at a moment: nothing of what came later, and only a part of the day's totals.
    func recorded(until moment: Date) -> HealthDay {
        guard moment < day.end(in: timeZone) else { return self }
        var day = self
        let last = minute(of: moment) ?? 0
        for minute in last..<minuteCount { (day.heartRate[minute], day.motion[minute], day.steps[minute], day.effort[minute]) = (nil, nil, nil, nil) }
        day.sleep = sleep.filter { $0.end <= moment }
        day.hrv = hrv.filter { $0.date <= moment }
        for list in [\HealthDay.respiratoryRate, \.oxygen, \.wristTemperature, \.breathingDisturbances, \.sound, \.caffeine] { day[keyPath: list] = self[keyPath: list].filter { $0.end <= moment } }
        day.workouts = workouts.filter { $0.end <= moment }
        day.mindful = mindful.filter { $0.end <= moment }
        day.totals = totals.mapValues { $0 * Double(last) / Double(minuteCount) }
        return day
    }
}
