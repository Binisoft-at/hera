import SwiftUI
import HeraCore

/// How much is left, how the day went and when the light goes out.
struct EnergyPage: View {
    let snapshot: HeraSnapshot

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            page(at: timeline.date)
        }
        .watchTitle(ScoreKind.energy.title)
        .navigationDestination(for: ScoreKind.self) { ScorePage(snapshot: snapshot, kind: $0) }
    }

    private func page(at date: Date) -> some View {
        let now = snapshot.energyNow(at: date), isCurrent = snapshot.isCurrent(at: date)
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.small) {
                // Without a number of today only the sentence below stands here. A dash of this size looks like a fault.
                if now != nil || isCurrent {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ScoreKind.energy.metric.text(now)).font(.title2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(now == nil ? Palette.label : Palette.text)
                        if let now { Text(LevelBand(now).title).font(.headline).foregroundStyle(ScoreKind.energy.ink) }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
                if isCurrent {
                    if snapshot.energy.count > 1 {
                        let ribbon = DayRibbon(snapshot: snapshot, now: date)
                        VStack(spacing: 2) {
                            EnergyRibbon(ribbon: ribbon)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(tr("Energy through the day", "Energie über den Tag"))
                                .accessibilityValue(spokenEnd)
                            times(ribbon.domain)
                        }
                    }
                } else {
                    // Energy is about this very moment. Of yesterday's nothing is left, and its curve would look like today's.
                    WaitingNote()
                }
                NavigationLink(value: ScoreKind.stress) { stress(at: date, word: isCurrent ? snapshot.score(.stress)?.word ?? "" : "") }.buttonStyle(.plain)
                if isCurrent, !endsAtBedtime, let bedtime = snapshot.bedtime { lightsOut(bedtime).font(.footnote) }
            }
            .besidePageDots()
        }
    }

    private func stress(at date: Date, word: String) -> some View {
        HStack(spacing: Space.medium) {
            ScoreRing(score: snapshot.result(.stress, at: date), size: 44, lineWidth: 5)
            VStack(alignment: .leading) {
                Text(ScoreKind.stress.title).font(.footnote.weight(.medium)).foregroundStyle(ScoreKind.stress.ink).accessibilityHidden(true)
                if !word.isEmpty { Text(word).font(.footnote).foregroundStyle(Palette.text) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private func lightsOut(_ bedtime: Date) -> some View {
        Text("\(StatSign.lightsOut.inline) \(ClockTime(bedtime).text)").foregroundStyle(ScoreKind.sleep.ink)
            .accessibilityLabel(tr("Lights out at \(ClockTime(bedtime).text)", "Licht aus um \(ClockTime(bedtime).text)"))
    }

    /// The forecast runs until the light goes out. Then that time stands right below its end and needs no line of its own.
    private var endsAtBedtime: Bool {
        guard snapshot.energy.count > 1, let bedtime = snapshot.bedtime, let last = snapshot.energy.last else { return false }
        return last.isForecast && abs(bedtime.timeIntervalSince(last.date)) <= 1_800
    }

    /// The first and the last hour of the chart, so its length means something.
    private func times(_ domain: ClosedRange<Date>) -> some View {
        HStack {
            Text(ClockTime(domain.lowerBound).text).foregroundStyle(Palette.label).accessibilityHidden(true)
            Spacer(minLength: 0)
            if endsAtBedtime, let bedtime = snapshot.bedtime {
                lightsOut(bedtime)
            } else {
                Text(ClockTime(domain.upperBound).text).foregroundStyle(Palette.label).accessibilityHidden(true)
            }
        }
        .font(.caption2.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private var spokenEnd: String {
        guard let last = snapshot.energy.last, last.isForecast else { return "" }
        let value = ScoreKind.energy.metric.text(last.value), time = ClockTime(last.date).text
        return tr("Probably \(value) at \(time)", "Um \(time) voraussichtlich \(value)")
    }
}

/// The line of the day, cut into what happened, and above each stretch what it was.
private struct EnergyRibbon: View {
    let ribbon: DayRibbon

    private static let circle: CGFloat = 14, mostSymbols = 6

    var body: some View {
        VStack(spacing: 3) {
            // Without phases, from an older iPhone, there is only the line.
            if !ribbon.phases.isEmpty { GeometryReader { space in lane(Double(space.size.width)) }.frame(height: Self.circle) }
            RibbonCanvas(ribbon: ribbon, style: .watch).frame(height: 54)
        }
    }

    private func lane(_ width: Double) -> some View {
        let phases = ribbon.phases, start = ribbon.domain.lowerBound, scale = width / ribbon.domain.upperBound.timeIntervalSince(start)
        let items = phases.map { RibbonLane.Item(start: $0.from.timeIntervalSince(start) * scale, width: $0.to.timeIntervalSince($0.from) * scale, weight: $0.weight) }
        let places = RibbonLane.place(items, in: width, minimum: Double(Self.circle), gap: 2)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(zip(phases, places).prefix(Self.mostSymbols)), id: \.0.id) { phase, place in
                if let place {
                    Image(systemName: phase.symbol)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Palette.background)
                        .frame(width: Self.circle, height: Self.circle)
                        .background(color(phase.kind).opacity(phase.isPlanned ? 0.6 : 1), in: .circle)
                        .offset(x: CGFloat(place.lowerBound + place.upperBound) / 2 - Self.circle / 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// The same colours as on the iPhone: what somebody did has one everywhere.
    private func color(_ kind: DayRibbon.Phase.Kind) -> Color {
        switch kind {
        case .sleep, .nap: ScoreKind.sleep.ink
        case .workout, .active: ScoreKind.strain.ink
        case .mindful: ScoreKind.recovery.ink
        case .tense: ScoreKind.stress.ink
        }
    }
}
