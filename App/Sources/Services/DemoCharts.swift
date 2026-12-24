#if DEBUG
import SwiftUI
import BinisoftKit
import HeraCore

/// `-DemoScreen charts`: every chart with a full day, for the pictures CI takes, whatever time it is there. "charts:dark" shows them on dark
/// cards, "charts:large" with very large text.
struct DemoCharts: View {
    @State private var demo: DemoDay?
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme

    private let look = LaunchOptions.current.screen?.split(separator: ":").dropFirst().first.map(String.init)

    var body: some View {
        // No page before the charts are there: otherwise -DemoScroll scrolls an empty one.
        ZStack {
            if let demo {
                HeraPage(spacing: Space.large) {
                    ribbons(demo)
                    night(demo.record)
                    trends
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .environment(\.colorScheme, look == "dark" ? .dark : scheme)
        .dynamicTypeSize(look == "large" ? .accessibility3 : .large)
        .task {
            demo = await Task.detached { DemoDay(day: DayKey(Date()), timeZone: .current) }.value
        }
    }

    @ViewBuilder private func ribbons(_ demo: DemoDay) -> some View {
        let record = demo.record
        let energy = DayRibbon.energy(record, forecast: demo.forecast), stress = DayRibbon.stress(record, bedtime: demo.bedtime)
        let strain = DayRibbon.strain(record, isToday: true), heart = DayRibbon.heart(record, health: calmer(demo.health), isToday: true)
        card("Energie") { DayRibbonView(ribbon: energy, facts: facts(energy, .energy), unit: .energy) }
        card("Energie, Finger auf dem Training") { DayRibbonView(ribbon: energy, facts: facts(energy, .energy), unit: .energy, previewFinger: at(12, demo)) }
        card("Energie, Finger auf der Vorschau") { DayRibbonView(ribbon: energy, facts: facts(energy, .energy), unit: .energy, previewFinger: at(22, demo)) }
        card("Stress") { DayRibbonView(ribbon: stress, facts: facts(stress, .stress), unit: .stress) }
        card("Stress, Finger am Rand") { DayRibbonView(ribbon: stress, facts: facts(stress, .stress), unit: .stress, previewFinger: at(1, demo)) }
        card("Belastung") {
            DayRibbonView(ribbon: strain, facts: facts(strain, .strain), target: record.target.low...max(record.target.low, record.target.high), unit: .strain)
        }
        card("Puls") { DayRibbonView(ribbon: heart, facts: facts(heart, .daytimeHeartRate), unit: .daytimeHeartRate) }
        caffeine(record, demo.health.caffeine)
        card("Start") { DayRibbonStrip(ribbon: energy) }
    }

    /// Strength training as a watch records it, up and down with the sets. The demo day jumps from one minute to the next.
    private func calmer(_ health: HealthDay) -> HealthDay {
        var health = health
        for minute in 696..<min(752, health.minuteCount) {
            health.heartRate[minute] = 122 + 9 * sin(Double(minute) / 4.5) - 14 * exp(-Double(minute - 696) / 5)
        }
        return health
    }

    @ViewBuilder private func night(_ record: DayRecord) -> some View {
        if let night = record.night {
            card("Nacht") {
                HypnogramChart(parts: night.spans.map { .init(start: $0.start, end: $0.end, stage: $0.stage) }, timeZone: night.timeZone,
                               amounts: night.stages.map { [.awake: night.awakeMinutes ?? 0, .rem: $0.remMinutes, .core: $0.coreMinutes, .deep: $0.deepMinutes] } ?? [:],
                               facts: [Stat(.fellAsleep, ClockTime(night.fellAsleep).text), Stat(.wokeUp, ClockTime(night.wokeUp).text)])
            }
        }
    }

    @ViewBuilder private var trends: some View {
        trend("Monat", .hrv, .month)
        trend("Jahr", .restingHeartRate, .year)
        trend("Woche", .steps, .week)
        trend("Vier Wochen", .steps, .month)
        trend("Um null", .netEnergy, .month)
        LoadWeeksCard()
        FoodSplitCard()
        EatenBurnedCard()
    }

    private func caffeine(_ record: DayRecord, _ doses: [TimedSample]) -> some View {
        let ribbon = DayRibbon.caffeine(record, curve: CaffeineModel().curve(doses, from: record.day.start(), to: record.day.end()), now: ClockTime(minutes: 940).date(on: record.day))
        return card("Koffein") { DayRibbonView(ribbon: ribbon, facts: [Stat(.taken, MetricID.caffeine.text(doses.map(\.value).reduce(0, +)))] + facts(ribbon, .caffeine), unit: .caffeine) }
    }

    private func trend(_ title: String, _ metric: MetricID, _ range: ChartRange) -> some View {
        let series = app.health[metric], today = DayKey(Date()), data = ChartData.make(series, metric: metric, range: range, end: today)
        return card(title) { TrendChart(metric: metric, data: data, usual: UsualBand(metric, series: series, from: data.from, to: data.to)) }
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
