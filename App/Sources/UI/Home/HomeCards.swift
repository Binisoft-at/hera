import SwiftUI
import BinisoftKit
import HeraCore

// MARK: Stress and Energy

/// How activated the body is right now, and how much energy is left for the day.
struct StressEnergyCard: View {
    let record: DayRecord

    @Environment(AppModel.self) private var app

    var body: some View {
        HomeSection(title: HomeCard.stressEnergy.title) {
            StressCard(stress: record.stress, isLive: app.isToday && record.stress.window.isRunning, timeZone: record.timeZone)
            EnergyCard(energy: record.energy, forecast: app.isToday ? app.health.tonight.forecast : nil)
        }
        #if DEBUG
        .task { if LaunchOptions.current.screen?.hasPrefix("charts") == true { app.sheet = .demoCharts } }
        #endif
    }
}

private struct StressCard: View {
    let stress: StressDay
    let isLive: Bool
    let timeZone: TimeZone

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button { app.open(.metric(.stress)) } label: {
            HeraCard {
                if stress.latest == nil && stress.score.value == nil { missing } else { content }
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
    }

    private var content: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.large)) : AnyLayout(HStackLayout(alignment: .center, spacing: Space.medium))
        return layout {
            VStack(alignment: .leading, spacing: Space.large) {
                header
                HStack(alignment: .top, spacing: Space.medium) {
                    fact(tr("Highest", "Höchster"), stress.highest?.value, stress.highest?.date)
                    fact(tr("Lowest", "Niedrigster"), stress.lowest?.value, stress.lowest?.date)
                    fact(tr("Average", "Schnitt"), stress.score.value ?? stress.daytimeStress, nil)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            dial
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Space.small) {
                if isLive { Circle().fill(ScoreKind.stress.ink).frame(width: 8, height: 8).accessibilityHidden(true) }
                Text(isLive ? tr("Stress today", "Stress heute") : ScoreKind.stress.title).font(.headline).foregroundStyle(Palette.text)
            }
            if isLive, let latest = stress.latest {
                let time = ClockTime(latest.date, timeZone: timeZone).text
                Text(tr("Last updated at \(time)", "Zuletzt um \(time)")).font(.footnote).foregroundStyle(Palette.label)
            } else if let gap = stress.gap {
                Text(gap.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
    }

    private func fact(_ title: String, _ value: Double?, _ date: Date?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Palette.label).lineLimit(1).minimumScaleFactor(0.7)
            Text(value.map { HeraFormat.number($0) } ?? "–").font(.title3.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
            if let date { Text(ClockTime(date, timeZone: timeZone).text).font(.caption2).foregroundStyle(Palette.label).monospacedDigit() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Now while the day runs, the whole day once it is over.
    private var shown: Double? { isLive ? stress.latest?.value : stress.score.value ?? stress.daytimeStress ?? stress.latest?.value }

    private var dial: some View {
        ArcDial(value: shown, range: 0...100, colors: ScoreKind.stress.gradient, size: 104) {
            VStack(spacing: 0) {
                Text(shown.map { HeraFormat.number($0) } ?? "–")
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(shown.map { LevelBand($0).title } ?? "").font(.caption).foregroundStyle(ScoreKind.stress.ink)
            }
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(maxWidth: 66)
        }
    }

    private var missing: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: ScoreKind.stress.symbol, tint: ScoreKind.stress.ink, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(ScoreKind.stress.title).font(.headline).foregroundStyle(Palette.text)
                Text(stress.gap?.text ?? tr("Nothing measured.", "Nichts gemessen.")).font(.footnote).foregroundStyle(Palette.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
        }
    }
}

private struct EnergyCard: View {
    let energy: EnergyDay
    let forecast: EnergyForecast?

    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(.metric(.energy)) } label: {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                        Image(systemName: ScoreKind.energy.symbol).foregroundStyle(ScoreKind.energy.ink).accessibilityHidden(true)
                        Text(ScoreKind.energy.title).font(.headline).foregroundStyle(Palette.text)
                        Spacer(minLength: Space.small)
                        if let word = energy.band?.title { Text(word).font(.subheadline).foregroundStyle(ScoreKind.energy.ink) }
                        Text(MetricID.energy.text(energy.score.value))
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(energy.score.value == nil ? Palette.label : Palette.text)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    VStack(spacing: 4) {
                        EnergyBarView(percent: energy.score.value ?? 0)
                        if let forecast, energy.score.value != nil { marker(forecast.atBedtime) }
                    }
                    if let text { Text(text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true) }
                }
                .multilineTextAlignment(.leading)
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
    }

    /// A small moon where the bar will probably be at bedtime.
    private func marker(_ percent: Double) -> some View {
        GeometryReader { proxy in
            let share = min(max(percent / 100, 0.02), 0.98)
            Image(systemName: "moon.fill")
                .font(.system(size: 10))
                .foregroundStyle(ScoreKind.sleep.ink)
                .position(x: proxy.size.width * share, y: 6)
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }

    private var text: String? {
        guard energy.score.value != nil else { return energy.score.state.isMissing ? tr("Hera needs a night with your watch on to start.", "Hera braucht für den Anfang eine Nacht mit Uhr am Handgelenk.") : nil }
        let estimated = energy.isEstimated ? tr("Partly estimated.", "Zum Teil geschätzt.") : nil
        let later = forecast.map { plan -> String in
            let value = MetricID.energy.text(plan.atBedtime)
            return tr("Probably about \(value) at bedtime.", "Zur Schlafenszeit voraussichtlich etwa \(value).")
        }
        let parts = [later, estimated].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

private extension ScoreState {
    var isMissing: Bool { !hasNumber }
}

// MARK: Health Monitor

/// The six signals of the night with their usual range. One sentence says whether anything stands out.
struct HomeMonitorCard: View {
    let record: DayRecord

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HomeSection(title: HomeCard.monitor.title, detail: record.isNightRunning == true ? tr("They come in the morning.", "Sie kommen am Morgen.")
            : HealthMonitor.summary(record.tiles)) {
            LazyVGrid(columns: HomeGrid.columns(typeSize), spacing: Space.medium) {
                ForEach(HealthMonitor.metrics, id: \.self) { metric in MetricTile(metric: metric, showsRail: true) }
            }
            // The quiet version of the body signal: a line here instead of a card on top.
            if record.body.level == .notice, let text = record.body.text {
                Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "info.circle") }
                    .font(.footnote)
                    .foregroundStyle(Palette.label)
            }
        }
    }
}

enum HomeGrid {
    /// Two tiles next to each other, one at the largest text sizes.
    static func columns(_ size: DynamicTypeSize) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Space.medium), count: size.isAccessibilitySize ? 1 : 2)
    }
}

// MARK: Favourites and own groups

struct HomeFavourites: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    private var metrics: [MetricID] { app.store.layout.favourites }

    var body: some View {
        HomeSection(title: HomeCard.favourites.title, actionTitle: tr("Edit", "Bearbeiten"), action: { app.open(.arrangeHome) }) {
            if metrics.isEmpty {
                HeraCard {
                    EmptyHint(symbol: "star", title: tr("No favourites yet", "Noch keine Favoriten"),
                              message: tr("Put the numbers you look at every day here.", "Hol dir die Werte hierher, die du jeden Tag ansiehst."),
                              actionTitle: tr("Choose favourites", "Favoriten wählen")) { app.open(.arrangeHome) }
                }
            } else {
                LazyVGrid(columns: HomeGrid.columns(typeSize), spacing: Space.medium) {
                    ForEach(metrics, id: \.self) { metric in MetricTile(metric: metric) }
                }
            }
        }
    }
}

/// Groups of metrics the person put together and wants to see here.
struct HomeGroups: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ForEach(app.store.layout.groups.filter { $0.isOnHome && !$0.metrics.isEmpty }) { group in
            HomeSection(title: group.title, actionTitle: tr("Edit", "Bearbeiten"), action: { app.open(.metricGroup(group.id)) }) {
                LazyVGrid(columns: HomeGrid.columns(typeSize), spacing: Space.medium) {
                    ForEach(group.metrics, id: \.self) { metric in MetricTile(metric: metric) }
                }
            }
        }
    }
}
