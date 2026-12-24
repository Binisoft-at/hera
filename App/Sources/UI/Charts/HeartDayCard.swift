import SwiftUI
import HeraCore

/// The heart rate through the day, on the pages about it. Its minutes stay on the iPhone: on the Mac, or on a day without a watch, there is no card.
struct HeartDayCard: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app
    @State private var health: HealthDay?

    private struct Trigger: Equatable {
        let day: DayKey
        let version: Int
    }

    var body: some View {
        // Something has to stand here for the task, and an empty view would never start one.
        VStack(spacing: 0) {
            if let health, health.day == record.day {
                let ribbon = DayRibbon.heart(record, health: health, isToday: app.isToday)
                if !ribbon.isEmpty {
                    MetricPanel(tr("Through the day", "Durch den Tag")) {
                        DayRibbonView(ribbon: ribbon, facts: facts(ribbon), names: app.workoutNames(record), unit: .daytimeHeartRate)
                    }
                }
            }
        }
        .task(id: Trigger(day: record.day, version: app.health.version)) {
            let found = await app.health.healthDay(record.day)
            if !Task.isCancelled { health = found }
        }
    }

    private func facts(_ ribbon: DayRibbon) -> [Stat] {
        func stat(_ sign: StatSign, _ point: DayRibbon.Point?) -> Stat? {
            point.map { Stat(sign, HeraFormat.number($0.value), detail: ribbon.time(of: $0).text) }
        }
        return [stat(.lowest, ribbon.lowest), ribbon.average.map { Stat(.average, HeraFormat.number($0)) }, stat(.highest, ribbon.highest)].compactMap { $0 }
    }
}
