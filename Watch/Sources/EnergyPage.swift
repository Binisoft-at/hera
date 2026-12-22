import SwiftUI
import HeraCore

/// How much is left, how the day went and when the light goes out.
struct EnergyPage: View {
    let snapshot: HeraSnapshot

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let now = snapshot.energyNow(at: timeline.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ScoreKind.energy.metric.text(now)).font(.title2.weight(.semibold).monospacedDigit())
                        if let now { Text(LevelBand(now).title).font(.headline).foregroundStyle(ScoreKind.energy.ink) }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    if snapshot.energy.count > 1 {
                        VStack(spacing: 2) {
                            curve(at: timeline.date).frame(height: 54)
                            times
                        }
                    }
                    HStack {
                        ScoreRing(score: snapshot.result(.stress, at: timeline.date), size: 44, lineWidth: 5)
                        VStack(alignment: .leading) {
                            Text(ScoreKind.stress.title).font(.footnote.weight(.medium)).foregroundStyle(ScoreKind.stress.ink)
                            Text(snapshot.isCurrent(at: timeline.date) ? snapshot.score(.stress)?.word ?? "" : "").font(.footnote)
                        }
                    }
                    if let bedtime = snapshot.bedtime, snapshot.isCurrent(at: timeline.date) {
                        Label(tr("Lights out at \(ClockTime(bedtime).text)", "Licht aus um \(ClockTime(bedtime).text)"), systemImage: ScoreKind.sleep.symbol)
                            .font(.footnote).foregroundStyle(ScoreKind.sleep.ink)
                    }
                }
                .besidePageDots()
            }
        }
        .watchTitle(ScoreKind.energy.title)
    }

    /// The first and the last hour of the curve, so its length means something.
    private var times: some View {
        HStack {
            Text((snapshot.energy.first?.date).map { ClockTime($0).text } ?? "")
            Spacer(minLength: 0)
            Text((snapshot.energy.last?.date).map { ClockTime($0).text } ?? "")
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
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
            for isForecast in [false, true] {
                var path = Path()
                // The dashed part starts where the measured one ends.
                let part = points.enumerated().filter { $0.element.isForecast == isForecast || (isForecast && $0.offset + 1 < points.count && points[$0.offset + 1].isForecast) }
                for (index, point) in part.map(\.element).enumerated() {
                    if index == 0 { path.move(to: place(point.date, point.value)) } else { path.addLine(to: place(point.date, point.value)) }
                }
                context.stroke(path, with: .color(ScoreKind.energy.gradient[1].opacity(isForecast ? 0.6 : 1)),
                               style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: isForecast ? [2, 5] : []))
            }
            if let value = snapshot.energyNow(at: now) {
                let middle = place(min(max(now, first), last), value)
                context.fill(Path(ellipseIn: CGRect(x: middle.x - 4, y: middle.y - 4, width: 8, height: 8)), with: .color(.white))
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
