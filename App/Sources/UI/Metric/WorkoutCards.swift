import SwiftUI
import Charts
import HeraCore

/// Heart rate from start to three minutes after the end, on the person's own zones.
struct WorkoutPulseCard: View {
    let workout: WorkoutRecord
    let samples: [TimedSample]
    let isLoading: Bool
    let anchors: HeartAnchors
    /// Minutes in zone 0…5, empty when unknown.
    let zoneMinutes: [Double]

    @Environment(AppModel.self) private var app
    @State private var touch: ChartTouch?

    private struct Band: Identifiable {
        let zone: HeartZone
        let low: Double
        let high: Double
        var id: Int { zone.rawValue }
    }

    var body: some View {
        MetricPanel(tr("Heart rate", "Puls"), info: LoadInfo.zones.text) {
            if samples.count > 1 {
                VStack(alignment: .leading, spacing: Space.small) {
                    ChartHeader(x: touch?.x, bubble: sample.map(bubble)) { StatStrip(stats: facts) }
                    chart.chartReveal()
                }
            } else if isLoading {
                RoundedRectangle(cornerRadius: Space.smallCorner, style: .continuous).fill(Palette.raised).frame(height: 242)
                    .accessibilityElement()
                    .accessibilityLabel(tr("Loading", "Lädt"))
            } else if app.health.isMirror, workout.averageHeartRate != nil {
                MetricNote(tr("Your Mac keeps the curves of about the last 60 days. Open this workout on your iPhone to see it.",
                              "Dein Mac behält die Kurven von etwa 60 Tagen. Öffne dieses Training auf deinem iPhone, um sie zu sehen."))
            } else {
                MetricNote(tr("No heart rate was recorded for this workout. I estimate it from its kind, length and effort.",
                              "Für dieses Training wurde kein Puls aufgezeichnet. Ich schätze es aus Art, Dauer und Anstrengung."))
            }
            if zoneMinutes.contains(where: { $0 >= 0.5 }) {
                Hairline()
                ZoneBars(minutes: zoneMinutes, names: HeartZone.allCases.map(zoneName))
            }
        }
        .sensoryFeedback(.selection, trigger: sample?.start)
    }

    private var facts: [Stat] {
        let values = samples.map(\.value)
        guard let low = values.min(), let high = values.max() else { return [] }
        // The same average and highest value as at the top of the page: the curve is a little smoother than the watch's own numbers.
        let peak = workout.peakHeartRate ?? workout.maxHeartRate ?? high
        return [Stat(.lowest, HeraFormat.number(low)), workout.averageHeartRate.map { Stat(.average, HeraFormat.number($0)) }, Stat(.highest, HeraFormat.number(peak))].compactMap { $0 }
    }

    private func bubble(_ sample: TimedSample) -> ChartBubble {
        let minute = HeraFormat.duration(minutes: max(0, sample.start.timeIntervalSince(workout.start) / 60).rounded()), zone = anchors.zone(sample.value)
        let isAfter = sample.start > workout.end
        return ChartBubble(value: MetricID.daytimeHeartRate.text(sample.value), moment: clock(sample.start), symbol: isAfter ? nil : "circle.fill", tint: color(zone),
                           note: isAfter ? tr("after the workout", "nach dem Training") : minute + " · " + zone.title)
    }

    private func clock(_ date: Date) -> String { ClockTime(date).text }

    private func color(_ zone: HeartZone) -> Color { Palette.zones[min(zone.rawValue, Palette.zones.count - 1)] }

    /// The line has the colour of the zone it runs through, with hard borders where the zones have theirs.
    private var byZone: LinearGradient {
        let shown = domain, span = shown.upperBound - shown.lowerBound
        let stops = bands.flatMap { band in
            [Gradient.Stop(color: color(band.zone), location: (band.low - shown.lowerBound) / span),
             Gradient.Stop(color: color(band.zone), location: (band.high - shown.lowerBound) / span)]
        }
        return LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
    }

    private var sample: TimedSample? {
        guard let date = touch?.date else { return nil }
        return samples.min { abs($0.start.timeIntervalSince(date)) < abs($1.start.timeIntervalSince(date)) }
    }

    private func zoneName(_ zone: HeartZone) -> String {
        let range = anchors.bpmRange(of: zone)
        guard let low = range.low else { return "\(zone.rawValue) · \(range.high.map { "< \($0 + 1)" } ?? zone.title)" }
        return "\(zone.rawValue) · ≥ \(low)"
    }

    private var domain: ClosedRange<Double> {
        let values = samples.map(\.value)
        let low = (values.min() ?? 60) - 8, high = (values.max() ?? 160) + 8
        return low...max(high, low + 40)
    }

    private var bands: [Band] {
        let shown = domain
        return HeartZone.allCases.compactMap { zone in
            let next = HeartZone(rawValue: zone.rawValue + 1)
            let low = zone == .veryLight ? shown.lowerBound : anchors.bpm(atReserve: zone.lowerBorder)
            let high = next.map { anchors.bpm(atReserve: $0.lowerBorder) } ?? shown.upperBound
            let from = max(low, shown.lowerBound), to = min(high, shown.upperBound)
            return to > from ? Band(zone: zone, low: from, high: to) : nil
        }
    }

    private var chart: some View {
        // The first minute can begin a few seconds before the workout.
        let start = min(samples.first?.start ?? workout.start, workout.start), end = max(samples.last?.start ?? workout.end, workout.end)
        return Chart {
            ForEach(bands) { band in
                RectangleMark(xStart: .value("From", start), xEnd: .value("To", end), yStart: .value("Low", band.low), yEnd: .value("High", band.high))
                    .foregroundStyle(color(band.zone).opacity(0.1))
            }
            ForEach(samples, id: \.start) { item in
                LineMark(x: .value("Time", item.start), y: .value("Heart rate", item.value))
                    .foregroundStyle(byZone)
                    .alignsMarkStylesWithPlotArea()
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            RuleMark(x: .value("End", workout.end)).foregroundStyle(Palette.axis).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            if let sample {
                RuleMark(x: .value("Time", sample.start)).foregroundStyle(Palette.text.opacity(0.55)).lineStyle(StrokeStyle(lineWidth: 1.5))
                PointMark(x: .value("Time", sample.start), y: .value("Heart rate", sample.value)).symbol {
                    Circle().fill(color(anchors.zone(sample.value))).frame(width: 2 * ChartSize.touched)
                        .padding(ChartSize.touchedRing - ChartSize.touched).background(Palette.card, in: .circle)
                }
            }
        }
        .chartXScale(domain: start...max(end, start.addingTimeInterval(60)))
        .chartYScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) { Text(clock(date)).font(.caption2).foregroundStyle(Palette.axis).fixedSize() }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(HeraFormat.number(number)).font(.caption2).foregroundStyle(Palette.axis) }
                }
            }
        }
        .chartReading($touch)
        .frame(height: 190)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Heart rate during the workout", "Puls während des Trainings"))
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        let values = samples.map(\.value)
        guard let low = values.min(), let high = values.max() else { return "" }
        let range = tr("From \(MetricID.daytimeHeartRate.text(low)) to \(MetricID.daytimeHeartRate.text(high))",
                       "Von \(MetricID.daytimeHeartRate.text(low)) bis \(MetricID.daytimeHeartRate.text(high))")
        // The same average as at the top of the page.
        guard let average = workout.averageHeartRate.map({ MetricID.daytimeHeartRate.text($0) }) else { return range }
        return range + ", " + tr("average \(average)", "im Schnitt \(average)")
    }
}

/// George's log of the session: sets per muscle, then the exercises with their best set.
struct WorkoutSetsCard: View {
    let session: StrengthSession

    var body: some View {
        let muscles = MuscleWork.of(session), exercises = ExerciseWork.of(session)
        if !muscles.isEmpty {
            MetricPanel(tr("Sets per muscle", "Sätze pro Muskel"),
                        detail: LocalText("From George, without warm-ups", "Aus George, ohne Aufwärmsätze", alone: .init(.george, "Without warm-ups", "Ohne Aufwärmsätze")).text,
                        info: tr("A muscle that only helps counts as part of a set.", "Ein Muskel, der nur mithilft, zählt als Teil eines Satzes.")) {
                let most = max(muscles.map(\.sets).max() ?? 1, 1)
                ForEach(muscles) { work in muscle(work, most) }
            }
        }
        if !exercises.isEmpty {
            MetricPanel(tr("Exercises", "Übungen"), detail: total(exercises)) {
                ForEach(Array(exercises.enumerated()), id: \.element.id) { index, work in
                    if index > 0 { Hairline() }
                    ValueRow(title: work.name, value: work.bestText ?? "–", note: setsText(work))
                }
                MetricNote(tr("On the right: your heaviest set.", "Rechts steht dein schwerster Satz."))
            }
        }
    }

    private func muscle(_ work: MuscleWork, _ most: Double) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            MetricLine {
                Text(work.muscle.title).foregroundStyle(Palette.body)
            } number: {
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    if work.volumeKg >= 1 { Text(kilograms(work.volumeKg)).font(.caption).foregroundStyle(Palette.label) }
                    Text(sets(work.sets)).fontWeight(.semibold).foregroundStyle(Palette.text)
                }
            }
            .font(.subheadline)
            .monospacedDigit()
            MetricAmountBar(value: work.sets, end: most, tint: ScoreKind.strain.ink, height: 9)
        }
        .accessibilityElement(children: .combine)
    }

    private func sets(_ count: Double) -> String {
        let isWhole = abs(count - count.rounded()) < 0.05
        let text = HeraFormat.number(count, decimals: isWhole ? 0 : 1)
        return isWhole && count.rounded() == 1 ? tr("1 set", "1 Satz") : tr("\(text) sets", "\(text) Sätze")
    }

    private func setsText(_ work: ExerciseWork) -> String {
        let count = sets(Double(work.sets))
        return work.volumeKg >= 1 ? count + " · " + kilograms(work.volumeKg) : count
    }

    private func kilograms(_ value: Double) -> String { MetricID.liftedVolume.text(value) }

    private func total(_ exercises: [ExerciseWork]) -> String {
        let count = sets(Double(exercises.reduce(0) { $0 + $1.sets })), volume = exercises.reduce(0) { $0 + $1.volumeKg }
        return volume >= 1 ? count + ", " + kilograms(volume) : count
    }
}

/// How fresh the used muscles were right after the workout and how long they need.
struct WorkoutMusclesCard: View {
    let worked: WorkedMuscles
    let end: Date

    var body: some View {
        if !worked.list.isEmpty {
            MetricPanel(LoadInfo.freshness.title, detail: tr("Right after the workout", "Direkt nach dem Training"), info: LoadInfo.freshness.text) {
                // Without knowing what worked, a figure would only claim something.
                if worked.origin != .unknown { BodyFigureView(states: states, height: 150).padding(.bottom, Space.small) }
                ForEach(worked.list) { muscle in row(muscle) }
                if worked.origin == .sport {
                    MetricNote(tr("I go by the muscles this sport usually works.", "Ich gehe von den Muskeln aus, die bei dieser Sportart meistens arbeiten."))
                }
                if worked.list.contains(where: \.isCalibrating) {
                    MetricNote(tr("I am still learning how much your muscles are used to.", "Ich lerne noch, wie viel deine Muskeln gewohnt sind."))
                }
            }
        }
    }

    private var states: [MuscleGroup: FreshnessState] {
        Dictionary(worked.list.map { ($0.muscle, $0.state) }) { first, _ in first }
    }

    private func row(_ muscle: MuscleFreshness) -> some View {
        let percent = HeraFormat.number(100 * muscle.freshness)
        return VStack(alignment: .leading, spacing: Space.small) {
            MetricLine {
                Text(muscle.muscle.title).foregroundStyle(Palette.body)
            } number: {
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    ShortText(ready(muscle)).font(.caption).foregroundStyle(Palette.label)
                    Text(tr("\(percent)%", "\(percent)\u{00A0}%")).fontWeight(.semibold).foregroundStyle(Palette.text).monospacedDigit()
                }
            }
            .font(.subheadline)
            SegmentBar(share: muscle.freshness, tint: muscle.state.tint, segments: 20)
        }
        .accessibilityElement(children: .combine)
    }

    /// A day and time the person can plan with instead of a number of hours.
    private func ready(_ muscle: MuscleFreshness) -> String {
        guard muscle.hoursUntilRecovered >= 0.5 else { return muscle.state.title }
        let date = end.addingTimeInterval(muscle.hoursUntilRecovered * 3_600)
        if date <= Date() { return tr("Fresh again since then", "Inzwischen wieder frisch") }
        // It is an estimate, so it names the hour and not the minute.
        let hour = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded() * 3_600)
        let next = DayKey(hour), today = DayKey(Date()), time = ClockTime(hour).text
        let day: String = switch next - today {
        case ...0: tr("today", "heute")
        case 1: tr("tomorrow", "morgen")
        case 2...6: HeraFormat.weekday(next.weekday)
        default: HeraFormat.day(next)
        }
        return tr("Fresh ≈ \(day) \(time)", "Frisch ≈ \(day) \(time)")
    }
}
