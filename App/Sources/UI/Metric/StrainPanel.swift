import SwiftUI
import Charts
import HeraCore

/// The two parts of strain, in every picture of them. Orange and grey blue can also be told apart without seeing red and green.
private enum LoadColor {
    static let heart = ScoreKind.strain.ink
    static let muscles = Palette.control
}

/// Strain: how the day built up, where it should end, and what it was made of.
struct StrainPanel: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app

    private var strain: StrainDay { record.strain }

    var body: some View {
        if strain.isKnown {
            StrainCurveCard(record: record)
            shares
            zones
        }
        workouts
        MetricReasons(card: app.scoreCard(.strain, in: record), footnote: strain.isKnown ? howItAddsUp : nil)
        LoadWeeksCard()
    }

    /// What strain is stands at the end of the page. Here only what explains the numbers above.
    private var howItAddsUp: String {
        tr("The closer you get to 100%, the more it takes. A raised pulse while you sit still counts as stress, not as strain.",
           "Je näher du an 100\u{00A0}% kommst, desto mehr braucht es dafür. Erhöhter Puls im Sitzen zählt als Stress, nicht als Belastung.")
    }

    // MARK: Shares

    @ViewBuilder private var shares: some View {
        let total = strain.cardioPoints + strain.muscularPoints
        if total > 0 {
            MetricPanel(tr("Heart and muscles", "Herz und Muskeln"), detail: tr("Load points of the day", "Belastungspunkte des Tages")) {
                let heart = CGFloat(strain.cardioPoints / total)
                GeometryReader { proxy in
                    HStack(spacing: 3) {
                        Capsule().fill(LoadColor.heart).frame(width: max(6, (proxy.size.width - 3) * heart))
                        Capsule().fill(LoadColor.muscles)
                    }
                }
                .frame(height: 12)
                .accessibilityHidden(true)
                HStack(alignment: .top, spacing: Space.large) {
                    share(tr("Heart", "Herz"), "heart.fill", LoadColor.heart, strain.cardioPoints, total, .cardioPoints)
                    share(tr("Muscles", "Muskeln"), "dumbbell.fill", LoadColor.muscles, strain.muscularPoints, total, .muscularPoints)
                }
                if let sets = strain.hardSets, sets > 0 {
                    Hairline()
                    MetricLink(metric: .hardSets, value: MetricID.hardSets.text(sets), note: strain.liftedVolume.map { liftedText($0) })
                }
            }
        }
    }

    private func liftedText(_ volume: Double) -> String {
        let text = MetricID.liftedVolume.text(volume)
        return tr("\(text) lifted", "\(text) bewegt")
    }

    private func share(_ title: String, _ symbol: String, _ color: Color, _ points: Double, _ total: Double, _ metric: MetricID) -> some View {
        Button { app.open(.metric(metric)) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label { Text(title).foregroundStyle(Palette.label) } icon: { Image(systemName: symbol).foregroundStyle(color) }.font(.footnote)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(HeraFormat.number(points)).font(.title3.weight(.semibold)).fontDesign(.rounded).foregroundStyle(Palette.text).monospacedDigit()
                    OpensPage()
                }
                let percent = HeraFormat.number(100 * points / total)
                Text(tr("\(percent)% of the points", "\(percent)\u{00A0}% der Punkte")).font(.caption).foregroundStyle(Palette.label)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: Zones

    @ViewBuilder private var zones: some View {
        if strain.zoneMinutes.dropFirst().contains(where: { $0 >= 0.5 }) {
            MetricPanel(LoadInfo.zones.title, detail: tr("Minutes, all day", "Minuten, ganzer Tag"), info: LoadInfo.zones.text) {
                ZoneBars(minutes: strain.zoneMinutes, names: HeartZone.allCases.map(\.rowTitle))
                MetricNote(tr("Zone 0 only counts during workouts, or it would show your whole day.",
                              "Zone 0 zählt nur im Training, sonst stünde hier dein ganzer Tag."))
            }
        }
    }

    // MARK: Workouts

    @ViewBuilder private var workouts: some View {
        MetricPanel(tr("Workouts", "Trainings")) {
            if record.workouts.isEmpty {
                Label(app.isToday ? tr("No workout yet today.", "Heute noch kein Training.") : tr("No workout on this day.", "Kein Training an diesem Tag."),
                      systemImage: "figure.walk")
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
            } else {
                ForEach(Array(record.workouts.enumerated()), id: \.element.id) { index, workout in
                    if index > 0 { Hairline() }
                    WorkoutRow(workout: workout, part: strain.parts.first { $0.workoutID == workout.id })
                }
            }
        }
    }
}

/// One workout with what it added to the day. Opens its page.
struct WorkoutRow: View {
    let workout: WorkoutRecord
    let part: StrainPart?
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(.workout(workout.id)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: workout.kind.symbol, tint: ScoreKind.strain.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.workoutName(workout)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(detail).font(.footnote).foregroundStyle(Palette.label)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                if let part {
                    Text("+" + HeraFormat.number(part.share)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
                }
                OpensPage()
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts = [ClockTime(workout.start).text, HeraFormat.duration(minutes: workout.activeMinutes)]
        if let bpm = workout.averageHeartRate { parts.append(MetricID.daytimeHeartRate.text(bpm)) }
        return parts.joined(separator: " · ")
    }
}

/// The day's curve with the target range behind it.
private struct StrainCurveCard: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app

    private struct Step: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    private var strain: StrainDay { record.strain }

    var body: some View {
        MetricPanel(tr("Through the day", "Durch den Tag"), detail: targetText, info: LoadInfo.target.text) {
            chart
            // Whether that is below or above the target already stands under the big number.
            if app.isToday, let hint = record.target.hint(points: points, sex: app.store.person.profile.sex) { MetricNote(hint) }
            if record.target.isStarter {
                MetricNote(tr("Still a general target. Hera needs 14 days to know your training.",
                              "Noch ein allgemeines Ziel. Hera braucht 14 Tage, um dein Training zu kennen."))
            } else if !record.target.usesRecovery {
                MetricNote(tr("Without recovery this morning, the target only follows your usual training.",
                              "Ohne Erholungswert von heute früh richtet sich das Ziel nur nach deinem üblichen Training."))
            }
        }
    }

    private var points: Double { strain.loadPoints ?? 0 }
    private var targetText: String { tr("Target \(record.target.rangeText)", "Ziel \(record.target.rangeText)") }

    private var steps: [Step] {
        let start = record.day.start(in: record.timeZone)
        return [Step(date: start, value: 0)] + strain.curve.enumerated().map { index, value in
            Step(date: start.addingTimeInterval(Double(index + 1) * 900), value: value)
        }
    }

    private var top: Double { min(100, max(record.target.high, strain.score.value ?? 0, 40) + 10) }

    private var chart: some View {
        // The day of a flight to the west is longer than its clock.
        let start = record.day.start(in: record.timeZone), end = max(record.day.end(in: record.timeZone), steps.last?.date ?? start)
        let tint = ScoreKind.strain.ink
        return Chart {
            RectangleMark(xStart: .value("From", start), xEnd: .value("To", end),
                          yStart: .value("Low", record.target.low), yEnd: .value("High", record.target.high))
                .foregroundStyle(tint.opacity(record.target.isPaused ? 0.08 : 0.2))
            ForEach(steps) { step in
                LineMark(x: .value("Time", step.date), y: .value("Strain", step.value))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = steps.last {
                PointMark(x: .value("Time", last.date), y: .value("Strain", last.value)).foregroundStyle(tint).symbolSize(46)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...top)
        .chartXAxis { hours }
        .chartYAxis { percent }
        .frame(height: 180)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Strain through the day", "Belastung durch den Tag"))
        .accessibilityValue(MetricID.strain.text(strain.score.value) + ", " + targetText)
    }

    private var hours: some AxisContent {
        AxisMarks(values: .stride(by: .hour, count: 6)) { value in
            AxisGridLine().foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let date = value.as(Date.self) { Text(ClockTime(date, timeZone: record.timeZone).text).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }

    private var percent: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine().foregroundStyle(Palette.hairline)
            AxisValueLabel {
                if let number = value.as(Double.self) { Text(HeraFormat.number(number)).font(.caption2).foregroundStyle(Palette.axis) }
            }
        }
    }
}

/// Load of the last eight weeks, heart below and muscles on top, always seven days up to the chosen one.
struct LoadWeeksCard: View {
    @Environment(AppModel.self) private var app

    private struct Week: Identifiable {
        let index: Int
        let last: DayKey
        /// nil without data. That is a gap and not a week without load.
        let cardio: Double?
        let muscular: Double?
        var id: Int { index }
        var isKnown: Bool { cardio != nil || muscular != nil }
        var total: Double { (cardio ?? 0) + (muscular ?? 0) }
    }

    private var weeks: [Week] {
        let cardio = app.health[.cardioLoad], muscular = app.health[.muscularLoad]
        return (0..<8).map { index in
            let day = app.day - (7 - index) * 7
            return Week(index: index, last: day, cardio: cardio[day], muscular: muscular[day])
        }
    }

    var body: some View {
        let weeks = weeks
        if weeks.contains(where: { $0.total > 0 }) {
            MetricPanel(tr("The last weeks", "Die letzten Wochen"), detail: tr("Load points in 7 days", "Belastungspunkte in 7 Tagen"),
                        info: LoadInfo.cardioLoad.text + "\n\n" + LoadInfo.muscularLoad.text) {
                chart(weeks)
                HStack(spacing: Space.large) {
                    legend(tr("Heart", "Herz"), LoadColor.heart)
                    legend(tr("Muscles", "Muskeln"), LoadColor.muscles)
                }
                // Only when it is true for every week without a bar.
                if weeks.contains(where: { !$0.isKnown }), !weeks.contains(where: { $0.isKnown && $0.total <= 0 }) {
                    MetricNote(tr("There are no data for a week without a bar.", "Für eine Woche ohne Balken gibt es keine Daten."))
                }
                if let record = app.health.records[app.day] {
                    Hairline()
                    MetricLink(metric: .cardioLoad, value: record.cardioLoad.status.title, note: record.cardioLoad.text)
                    MetricLink(metric: .muscularLoad, value: record.muscularLoad.status.title, note: record.muscularLoad.text)
                }
            }
        }
    }

    private func chart(_ weeks: [Week]) -> some View {
        Chart(weeks) { week in
            BarMark(x: .value("Week", name(week)), y: .value("Heart", week.cardio ?? 0), width: .ratio(0.62))
                .foregroundStyle(LoadColor.heart.opacity(week.index == 7 ? 1 : 0.8))
            BarMark(x: .value("Week", name(week)), y: .value("Muscles", week.muscular ?? 0), width: .ratio(0.62))
                .foregroundStyle(LoadColor.muscles.opacity(week.index == 7 ? 1 : 0.8))
        }
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let text = value.as(String.self) { Text(text).font(.caption2).foregroundStyle(Palette.axis) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Palette.hairline)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(HeraFormat.number(number)).font(.caption2).foregroundStyle(Palette.axis) }
                }
            }
        }
        .frame(height: 150)
        // Eight dates have to fit below the bars.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Load of the last eight weeks", "Belastung der letzten acht Wochen"))
        .accessibilityValue(spoken(weeks))
    }

    private func spoken(_ weeks: [Week]) -> String {
        var parts: [String] = []
        if let last = weeks.last, last.isKnown {
            let heart = MetricID.cardioLoad.text(last.cardio), muscles = MetricID.muscularLoad.text(last.muscular)
            parts.append(tr("Last 7 days: heart \(heart), muscles \(muscles)", "Letzte 7 Tage: Herz \(heart), Muskeln \(muscles)"))
        }
        let earlier = weeks.dropLast().filter(\.isKnown).map(\.total)
        if let low = earlier.min(), let high = earlier.max() {
            let from = HeraFormat.number(low), to = HeraFormat.number(high)
            parts.append(tr("in the weeks before together from \(from) to \(to)", "in den Wochen davor zusammen von \(from) bis \(to)"))
        }
        return parts.joined(separator: ", ")
    }

    /// The last day of the week, "12.6."
    private func name(_ week: Week) -> String { "\(week.last.dayOfMonth).\(week.last.month)." }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: Space.small) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(title).font(.caption).foregroundStyle(Palette.label)
        }
        .accessibilityHidden(true)
    }
}
