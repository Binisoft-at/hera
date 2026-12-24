#if DEBUG
import SwiftUI
import BinisoftKit
import HeraCore

/// `-DemoScreen charts`: every chart with a full day, for the pictures CI takes, whatever time it is there. "charts:dark" shows them on dark
/// cards, "charts:large" with very large text.
struct DemoCharts: View {
    @State private var demo: DemoDay?
    @Environment(\.colorScheme) private var scheme

    private let look = LaunchOptions.current.screen?.split(separator: ":").dropFirst().first.map(String.init)

    var body: some View {
        HeraPage(spacing: Space.large) {
            if let demo { charts(demo) }
        }
        .environment(\.colorScheme, look == "dark" ? .dark : scheme)
        .dynamicTypeSize(look == "large" ? .accessibility3 : .large)
        .task {
            demo = await Task.detached { DemoDay(day: DayKey(Date()), timeZone: .current) }.value
        }
    }

    @ViewBuilder private func charts(_ demo: DemoDay) -> some View {
        let record = demo.record
        let energy = DayRibbon.energy(record, forecast: demo.forecast), stress = DayRibbon.stress(record, bedtime: demo.bedtime)
        let strain = DayRibbon.strain(record, isToday: true), heart = DayRibbon.heart(record, health: demo.health, isToday: true)
        card("Energie") { DayRibbonView(ribbon: energy, facts: facts(energy, .energy), unit: .energy) }
        card("Energie, Finger auf dem Training") { DayRibbonView(ribbon: energy, facts: facts(energy, .energy), unit: .energy, previewFinger: at(12, demo)) }
        card("Energie, Finger auf der Vorschau") { DayRibbonView(ribbon: energy, facts: facts(energy, .energy), unit: .energy, previewFinger: at(22, demo)) }
        card("Stress") { DayRibbonView(ribbon: stress, facts: facts(stress, .stress), unit: .stress) }
        card("Stress, Finger am Rand") { DayRibbonView(ribbon: stress, facts: facts(stress, .stress), unit: .stress, previewFinger: at(1, demo)) }
        card("Belastung") {
            DayRibbonView(ribbon: strain, facts: facts(strain, .strain), target: record.target.low...max(record.target.low, record.target.high), unit: .strain)
        }
        card("Puls") { DayRibbonView(ribbon: heart, facts: facts(heart, .daytimeHeartRate), unit: .daytimeHeartRate) }
        card("Start") { DayRibbonStrip(ribbon: energy) }
    }

    private func card(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(verbatim: title).font(.footnote).foregroundStyle(Palette.label)
                content()
            }
        }
    }

    private func at(_ hour: Int, _ demo: DemoDay) -> Date { ClockTime(minutes: hour * 60).date(on: demo.record.day) }

    private func facts(_ ribbon: DayRibbon, _ unit: MetricID) -> [Stat] {
        func stat(_ sign: StatSign, _ point: DayRibbon.Point?) -> Stat? { point.map { Stat(sign, unit.text($0.value), detail: ribbon.time(of: $0).text) } }
        if ribbon.topic == .stress || ribbon.topic == .heart {
            return [stat(.lowest, ribbon.lowest), ribbon.average.map { Stat(.average, unit.text($0)) }, stat(.highest, ribbon.highest)].compactMap { $0 }
        }
        return [ribbon.topic == .energy ? stat(.wokeUp, ribbon.highest) : nil, ribbon.now.map { Stat(.now, unit.text($0.value)) },
                ribbon.atBedtime.map { Stat(.bedtime, "≈\u{00A0}" + unit.text($0.value)) }].compactMap { $0 }
    }
}
#endif
