import SwiftUI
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
                    MetricLink(metric: .hardSets, value: MetricID.hardSets.text(sets), note: strain.liftedVolume.map { MetricID.liftedVolume.text($0) },
                               spokenNote: strain.liftedVolume.map { liftedText($0) })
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
                ShortText(tr("\(percent)%", "\(percent)\u{00A0}%"), spoken: tr("\(percent)% of the points", "\(percent)\u{00A0}% der Punkte")).font(.caption).foregroundStyle(Palette.label)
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
            MetricPanel(LoadInfo.zones.title, detail: tr("Minutes", "Minuten"), spokenDetail: tr("Minutes, all day", "Minuten, ganzer Tag"), info: LoadInfo.zones.text) {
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
                    WorkoutRow(workout: workout, points: strain.parts.first { $0.workoutID == workout.id }.map(strain.points))
                }
            }
        }
    }
}

/// One workout with what it added to the day. Opens its page.
struct WorkoutRow: View {
    let workout: WorkoutRecord
    /// What it added to the day.
    let points: Int?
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
                if let points {
                    Text("+" + HeraFormat.number(Double(points))).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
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

    private var strain: StrainDay { record.strain }

    var body: some View {
        MetricPanel(tr("Through the day", "Durch den Tag"), info: LoadInfo.target.text) {
            MindfulReader(record: record) { mindful in
                DayRibbonView(ribbon: .strain(record, mindful: mindful, isToday: app.isToday), facts: facts, target: target,
                              names: app.workoutNames(record), unit: .strain)
            }
            // Whether that is below or above the target already stands under the big number.
            if app.isToday, let hint = record.target.hint(points: strain.loadPoints ?? 0, sex: app.store.person.profile.sex) { MetricNote(hint) }
            if record.target.isStarter {
                MetricNote(tr("Still a general target. I need 14 days to know your training.",
                              "Noch ein allgemeines Ziel. Ich brauche 14 Tage, um dein Training zu kennen."))
            } else if !record.target.usesRecovery {
                MetricNote(tr("Without recovery this morning, the target only follows your usual training.",
                              "Ohne Erholungswert von heute früh richtet sich das Ziel nur nach deinem üblichen Training."))
            }
        }
    }

    /// Nothing to aim at on a sick day.
    private var target: ClosedRange<Double>? {
        guard !record.target.isPaused else { return nil }
        return min(record.target.low, record.target.high)...max(record.target.low, record.target.high)
    }

    private var facts: [Stat] {
        var facts: [Stat] = []
        if let value = strain.score.value { facts.append(Stat(app.isToday ? .now : .evening, MetricID.strain.text(value))) }
        if target != nil { facts.append(Stat(.target, record.target.rangeText)) }
        return facts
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
            MetricPanel(tr("The last weeks", "Die letzten Wochen"), detail: tr("Points / 7 days", "Punkte / 7 Tage"),
                        spokenDetail: tr("Load points in 7 days", "Belastungspunkte in 7 Tagen"),
                        info: LoadInfo.cardioLoad.text + "\n\n" + LoadInfo.muscularLoad.text) {
                chart(weeks)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("Load of the last eight weeks", "Belastung der letzten acht Wochen"))
                    .accessibilityValue(spoken(weeks))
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
        let known = weeks.filter(\.isKnown).map(\.total)
        let lines = ChartData.axis(low: 0, high: known.max() ?? 0, minimumSpan: 30, isWhole: true), top = lines.last ?? 1
        return ColumnChart(columns: weeks.map(name),
                           pieces: weeks.flatMap {
                               ColumnChart<ColumnLegend>.stack(name($0), [($0.cardio ?? 0, LoadColor.heart), ($0.muscular ?? 0, LoadColor.muscles)],
                                                               opacity: $0.index == 7 ? 1 : 0.6, top: top)
                           },
                           lines: lines, average: known.count > 1 ? Stats.mean(known) : nil, tint: LoadColor.heart,
                           bubble: { column in weeks.first { name($0) == column && $0.isKnown }.map(bubble) }) {
            ColumnLegend(items: [.init(title: tr("Heart", "Herz"), color: LoadColor.heart), .init(title: tr("Muscles", "Muskeln"), color: LoadColor.muscles)])
        }
    }

    private func bubble(_ week: Week) -> ChartBubble {
        let heart = HeraFormat.number(week.cardio ?? 0), muscles = HeraFormat.number(week.muscular ?? 0)
        return ChartBubble(value: HeraFormat.number(week.total), moment: HeraFormat.days(week.last - 6, week.last),
                           note: tr("Heart \(heart) · Muscles \(muscles)", "Herz \(heart) · Muskeln \(muscles)"))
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
}
