import Foundation
import HeraBase
import HeraReadiness
import HeraSleep

/// Bedtime, caffeine and the rest of the day's energy, worked out for "now".
public struct TonightPlan: Codable, Equatable, Sendable {
    public var bedtime: BedtimePlan?
    public var caffeine: CaffeineDay?
    public var forecast: EnergyForecast?

    public init(bedtime: BedtimePlan? = nil, caffeine: CaffeineDay? = nil, forecast: EnergyForecast? = nil) {
        self.bedtime = bedtime
        self.caffeine = caffeine
        self.forecast = forecast
    }

    /// - Parameter slim: the `SleepEngine.historyDays` before today, today, and tomorrow when there is one.
    init(_ record: DayRecord?, slim: [HealthDay], context: DayContext) {
        self.init()
        let now = context.now, zone = context.timeZone, today = context.today
        let local = WallClock(days: slim, notes: context.sleepNotes, serena: context.serena, timeZone: zone)
        guard let bedtime = SleepEngine.tonight(days: local.days, notes: local.notes, serena: local.serena, outlook: context.outlook, profile: context.profile,
                                                settings: context.sleepSettings, now: now, timeZone: zone) else { return }
        self.bedtime = bedtime
        let doses = slim.filter { $0.day >= today - 1 }.flatMap(\.caffeine)
        caffeine = context.caffeine.day(doses: doses, now: now, bedtime: bedtime.lightsOut, timeZone: zone)
        if let record, record.day == today, record.energy.score.value != nil, let state = record.energy.endState {
            forecast = EnergyEngine.forecast(from: state, now: now, bedtime: bedtime.lightsOut, stress: record.stress.daytimeStress)
        }
    }
}
