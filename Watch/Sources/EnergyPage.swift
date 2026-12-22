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
                        VStack(spacing: 2) {
                            curve(at: date).frame(height: 54)
                            times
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
        Text(tr("Lights out at \(ClockTime(bedtime).text)", "Licht aus um \(ClockTime(bedtime).text)")).foregroundStyle(ScoreKind.sleep.ink)
    }

    /// The forecast runs until the light goes out. Then that time stands right below its end and needs no line of its own.
    private var endsAtBedtime: Bool {
        guard snapshot.energy.count > 1, let bedtime = snapshot.bedtime, let last = snapshot.energy.last else { return false }
        return last.isForecast && abs(bedtime.timeIntervalSince(last.date)) <= 1_800
    }

    /// The first and the last hour of the curve, so its length means something.
    private var times: some View {
        HStack {
            Text((snapshot.energy.first?.date).map { ClockTime($0).text } ?? "").foregroundStyle(Palette.label).accessibilityHidden(true)
            Spacer(minLength: 0)
            if endsAtBedtime, let bedtime = snapshot.bedtime {
                lightsOut(bedtime)
            } else {
                Text((snapshot.energy.last?.date).map { ClockTime($0).text } ?? "").foregroundStyle(Palette.label).accessibilityHidden(true)
            }
        }
        .font(.caption2.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func curve(at now: Date) -> some View {
        Canvas { context, size in
            let points = snapshot.energy
            guard let first = points.first?.date, let last = points.last?.date, last > first else { return }
            func place(_ date: Date, _ value: Double) -> CGPoint {
                CGPoint(x: size.width * date.timeIntervalSince(first) / last.timeIntervalSince(first), y: 3 + (size.height - 6) * (1 - value / 100))
            }
            var ground = Path()
            ground.move(to: CGPoint(x: 0, y: size.height - 0.5))
            ground.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            context.stroke(ground, with: .color(Palette.track), lineWidth: 1)
            var measured = points.filter { !$0.isForecast }.map { place($0.date, $0.value) }
            let forecast = points.filter(\.isForecast), dot = snapshot.energyNow(at: now).map { place(min(max(now, first), last), $0) }
            // Up to the dot, unless the iPhone has been silent for so long that the dot is on the forecast already.
            if let dot, forecast.first.map({ $0.date > now }) ?? true { measured.append(dot) }
            let ahead = Array(measured.suffix(1)) + forecast.map { place($0.date, $0.value) }
            let color = ScoreKind.energy.gradient[1]
            context.stroke(Path { $0.addLines(measured) }, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            context.stroke(Path { $0.addLines(ahead) }, with: .color(color.opacity(0.6)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [2, 5]))
            if let middle = dot {
                context.fill(Path(ellipseIn: CGRect(x: middle.x - 4, y: middle.y - 4, width: 8, height: 8)), with: .color(Palette.text))
            }
        }
        .accessibilityLabel(tr("Energy through the day", "Energie über den Tag"))
        .accessibilityValue(spokenEnd)
    }

    private var spokenEnd: String {
        guard let last = snapshot.energy.last, last.isForecast else { return "" }
        let value = ScoreKind.energy.metric.text(last.value), time = ClockTime(last.date).text
        return tr("Probably \(value) at \(time)", "Um \(time) voraussichtlich \(value)")
    }
}
