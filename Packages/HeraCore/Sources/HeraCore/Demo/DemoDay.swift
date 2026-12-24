import Foundation
import HeraBase
import HeraReadiness

/// One made-up day on which a lot happens: a walk in the morning, two short meditations, strength training before lunch and a nap. The clock
/// stands at 15:40, so charts have a now, a forecast and something before it, whatever time the pictures are taken at.
public struct DemoDay: Sendable {
    public let record: DayRecord
    public let health: HealthDay
    public let forecast: EnergyForecast?
    public let now: Date
    public let bedtime: Date

    public init(day today: DayKey, timeZone: TimeZone) {
        func at(_ hour: Int, _ minute: Int) -> Date { ClockTime(minutes: hour * 60 + minute).date(on: today, timeZone: timeZone) }
        now = at(15, 40)
        bedtime = at(22, 45)
        let demo = DemoHealth(count: 75, now: now, timeZone: timeZone)
        var days = demo.days
        if let index = days.firstIndex(where: { $0.day == today }) {
            var day = days[index]
            func fill(_ from: Int, _ to: Int, _ change: (Int) -> Void) { for minute in from..<min(to, day.minuteCount) { change(minute) } }
            fill(8 * 60, 8 * 60 + 40) { day.heartRate[$0] = 96; day.motion[$0] = 1; day.steps[$0] = 95; day.effort[$0] = 3.2 }
            day.mindful = [DateInterval(start: at(10, 20), end: at(10, 26)), DateInterval(start: at(10, 27), end: at(10, 33))]
            day.workouts = [WorkoutRecord(id: UUID(uuidString: "D0000000-0000-4000-8000-000000000001") ?? UUID(), kind: .strength, start: at(11, 36), end: at(12, 32))]
            fill(11 * 60 + 36, 12 * 60 + 32) { day.heartRate[$0] = 118 + Double($0 % 7) * 3; day.motion[$0] = 1; day.effort[$0] = 4.5 }
            let watch = day.sleep.first
            day.sleep.append(SleepSegmentRecord(start: at(13, 40), end: at(14, 5), stage: .core, sourceID: watch?.sourceID ?? "watch",
                                                sourceName: watch?.sourceName ?? "Watch", productType: watch?.productType))
            fill(13 * 60 + 40, 14 * 60 + 5) { day.heartRate[$0] = 54; day.motion[$0] = 0; day.steps[$0] = nil; day.effort[$0] = 0.9 }
            days[index] = day
        }
        let first = today - 60, context = DayContext(profile: DemoHealth.profile, strength: demo.strength, startedOn: first, now: now, timeZone: timeZone)
        var run = DayRun(range: first...today, slim: days.filter { $0.day >= first - DayRun.slimDaysBefore }.map(\.slim), memories: [], context: context)
        record = run.calculate(to: today, from: days.filter { $0.day >= first - 2 }).last!.record
        health = days.last { $0.day == today } ?? HealthDay(day: today, timeZoneID: timeZone.identifier)
        forecast = record.energy.endState.flatMap { [now, bedtime, stress = record.stress.daytimeStress] in
            EnergyEngine.forecast(from: $0, now: now, bedtime: bedtime, stress: stress)
        }
    }
}
