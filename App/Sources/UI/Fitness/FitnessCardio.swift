import SwiftUI
import HeraCore

/// Heart and endurance: time and energy so far, VO₂max, recovery of the pulse, where the minutes go and the zones of the week.
struct FitnessCardioSection: View {
    @Binding var span: FitnessSpan

    @Environment(AppModel.self) private var app
    @State private var zones: [DayKey: [Double]] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            header
            FitnessGrid {
                FitnessTotalCard(metric: .exerciseMinutes, span: span)
                FitnessTotalCard(metric: .activeEnergy, span: span)
                FitnessVO2Card()
                FitnessRecoveryCard()
            }
            FitnessGrid(minimum: 300) {
                FitnessFocusCard(focus: CardioFocus(endingOn: app.day, zoneMinutes: zones))
                FitnessZonesCard(minutes: week, activity: WeeklyActivity.week(endingOn: app.day, zoneMinutes: zones))
            }
        }
        .task(id: ZoneRequest(day: app.day, version: app.health.version)) { await loadZones() }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text(tr("Cardio", "Cardio")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.medium)
            Picker(tr("Period", "Zeitraum"), selection: $span) {
                ForEach(FitnessSpan.allCases) { span in Text(span.title).tag(span) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 210)
        }
    }

    // MARK: Zones

    private struct ZoneRequest: Equatable {
        var day: DayKey
        var version: Int
    }

    /// Minutes per zone in the seven days up to the chosen one. nil without a heart rate.
    private var week: [Double]? {
        let known = app.day.lastDays(7).compactMap { zones[$0] }
        guard !known.isEmpty else { return nil }
        return known.reduce(into: Array(repeating: 0.0, count: 6)) { sum, day in
            for index in sum.indices where index < day.count { sum[index] += day[index] }
        }
    }

    /// Cardio focus looks at four weeks. They are in memory for the newest days; for older ones they come from the archive.
    private func loadZones() async {
        let day = app.day, first = day - 27
        let known = app.health.records.values.filter { $0.day >= first && $0.day <= day }
        zones = known.map(\.strain).zoneSeries
        guard known.count < 28, let stored = try? await app.health.archive.records(from: first, to: day), !Task.isCancelled else { return }
        let all = stored.map(\.strain).zoneSeries.merging(zones) { _, new in new }
        if all != zones { zones = all }
    }
}

/// The look all small cards on this page share.
private struct FitnessSmallCard<Extra: View>: View {
    let metric: MetricID
    let value: String
    let note: String
    var spokenNote: String?
    let isKnown: Bool
    @ViewBuilder var extra: Extra

    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(.metric(metric)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                FitnessCardTitle(title: metric.title, symbol: metric.symbol, tint: metric.tint)
                Text(value)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(isKnown ? Palette.text : Palette.label)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                ShortText(note, spoken: spokenNote).font(.caption).foregroundStyle(Palette.label).lineLimit(2...3)
                extra.frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity, alignment: .bottom)
            }
            .padding(Space.medium)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
        .metricMenu(metric)
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Opens the history", "Öffnet den Verlauf"))
    }
}

/// The small line from edge to edge of a card, like the charts in the cards next to it.
private struct FitnessWideLine: View {
    let values: [Double?]
    let colors: [Color]

    var body: some View {
        GeometryReader { proxy in Sparkline(values: values, colors: colors, size: proxy.size) }.frame(height: 40)
    }
}

/// VO₂max with the plain word for the person's age, and the last half year as a line.
private struct FitnessVO2Card: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let glance = app.health.glance(.vo2Max, on: app.day)
        FitnessSmallCard(metric: .vo2Max, value: glance.valueText, note: note(glance.value), isKnown: glance.value != nil) {
            if glance.hasLine { FitnessWideLine(values: glance.line, colors: MetricID.vo2Max.gradient) }
        }
    }

    private func note(_ value: Double?) -> String {
        guard let value else { return tr("Comes from outdoor walks and runs", "Kommt vom Gehen und Laufen im Freien") }
        let profile = app.store.person.profile
        guard let age = profile.age(on: app.day), let sex = profile.sex, let rating = VO2MaxRating(vo2Max: value, age: age, sex: sex) else {
            return tr("Add your age in the settings to compare it", "Trag dein Alter in den Einstellungen ein, um zu vergleichen")
        }
        guard !rating.isBeyondTable else { return rating.level.title + ". " + rating.text }
        let share = MetricID.strain.text(rating.percentile)
        return rating.level.title + ". " + tr("Higher than \(share) at your age", "Höher als bei \(share) in deinem Alter")
    }
}

/// How far the pulse falls in the first minute after a workout.
private struct FitnessRecoveryCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let glance = app.health.glance(.heartRateRecovery, on: app.day)
        FitnessSmallCard(metric: .heartRateRecovery, value: glance.valueText, note: note(glance.value, drop: tr("↓ after 1\u{00A0}min", "↓ nach 1\u{00A0}min")),
                         spokenNote: note(glance.value, drop: tr("Drop in the first minute", "Abfall in der ersten Minute")), isKnown: glance.value != nil) {
            if glance.hasLine { FitnessWideLine(values: glance.line, colors: MetricID.heartRateRecovery.gradient) }
        }
    }

    private func note(_ value: Double?, drop: String) -> String {
        guard let value else { return tr("Needs a workout with a raised pulse", "Braucht ein Training mit erhöhtem Puls") }
        return HeartRateRecovery.Level(bpm: value).title + " · " + drop
    }
}

// MARK: Focus

/// Where the cardio minutes of the last four weeks went: easy, hard, very hard. The outline marks what endurance training usually looks like.
private struct FitnessFocusCard: View {
    let focus: CardioFocus?

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LoadInfo.cardioFocus.title).font(.headline).foregroundStyle(Palette.text)
                        ShortText(tr("4 weeks incl. everyday life", "4 Wochen inkl. Alltag"),
                                  spoken: tr("Last 4 weeks, everyday life included", "Letzte 4 Wochen, auch im Alltag"))
                            .font(.footnote).foregroundStyle(Palette.label)
                    }
                    Spacer(minLength: 0)
                    FitnessInfoButton(info: .cardioFocus).padding(-10)
                }
                if let focus { bars(focus) } else { empty }
            }
        }
    }

    @ViewBuilder private func bars(_ focus: CardioFocus) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(MetricID.strain.text(focus.share(focus.main) * 100)).font(.title2.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
            Text(focus.main.title).font(.subheadline).foregroundStyle(Palette.body)
        }
        .accessibilityElement(children: .combine)
        VStack(spacing: Space.medium) {
            ForEach(CardioFocus.Bucket.allCases, id: \.self) { bucket in row(bucket, focus) }
        }
        // VoiceOver reads the range with every row.
        Text(tr("The outline shows what is usual in endurance training.", "Der Rahmen zeigt, was im Ausdauertraining üblich ist."))
            .font(.caption).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
        if let missing = focus.missing {
            Text(missing.hint).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ bucket: CardioFocus.Bucket, _ focus: CardioFocus) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(bucket.title).foregroundStyle(Palette.body)
                ShortText(zones(bucket)).foregroundStyle(Palette.label)
                Spacer(minLength: Space.small)
                Text(HeraFormat.duration(minutes: focus.minutes(bucket))).foregroundStyle(Palette.label)
                Text(MetricID.strain.text(focus.share(bucket) * 100)).fontWeight(.semibold).foregroundStyle(Palette.text).frame(minWidth: 44, alignment: .trailing)
            }
            .font(.footnote)
            .monospacedDigit()
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.track.opacity(0.6))
                    if focus.share(bucket) > 0 { Capsule().fill(color(bucket)).frame(width: max(6, width * CGFloat(focus.share(bucket)))) }
                    Capsule().strokeBorder(Palette.text.opacity(0.45), lineWidth: 1.2)
                        .frame(width: max(6, width * CGFloat(bucket.guide.upperBound - bucket.guide.lowerBound)))
                        .offset(x: width * CGFloat(bucket.guide.lowerBound))
                }
            }
            .frame(height: 10)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Usual in endurance training: \(guide(bucket))", "Üblich im Ausdauertraining: \(guide(bucket))"))
    }

    private func guide(_ bucket: CardioFocus.Bucket) -> String {
        "\(HeraFormat.number(bucket.guide.lowerBound * 100))–\(MetricID.strain.text(bucket.guide.upperBound * 100))"
    }

    /// "Hard" is also the name of a single zone, so the numbers say which ones are meant.
    private func zones(_ bucket: CardioFocus.Bucket) -> String {
        switch bucket {
        case .lowAerobic: tr("Zones 1–2", "Zone 1–2")
        case .highAerobic: tr("Zones 3–4", "Zone 3–4")
        case .anaerobic: "Zone 5"
        }
    }

    private func color(_ bucket: CardioFocus.Bucket) -> Color {
        switch bucket {
        case .lowAerobic: Palette.zones[2]
        case .highAerobic: Palette.zones[4]
        case .anaerobic: Palette.zones[5]
        }
    }

    private var empty: some View {
        Text(tr("Hera needs about an hour of cardio in four weeks to show this.", "Hera braucht dafür etwa eine Stunde Cardio in vier Wochen."))
            .font(.subheadline).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Zones

/// Minutes in each heart rate zone in the last seven days, and how they add up to the 150 minutes a week that are widely recommended.
private struct FitnessZonesCard: View {
    let minutes: [Double]?
    let activity: WeeklyActivity?

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LoadInfo.zones.title).font(.headline).foregroundStyle(Palette.text)
                        ShortText(tr("7 days incl. everyday life", "7 Tage inkl. Alltag"),
                                  spoken: tr("Last 7 days, everyday life included", "Letzte 7 Tage, auch im Alltag"))
                            .font(.footnote).foregroundStyle(Palette.label)
                    }
                    Spacer(minLength: 0)
                    FitnessInfoButton(info: .zones).padding(-10)
                }
                if let minutes, minutes.dropFirst().reduce(0, +) >= 1 { content(minutes) } else { empty }
            }
        }
    }

    @ViewBuilder private func content(_ minutes: [Double]) -> some View {
        let main = mainZone(minutes)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(HeraFormat.duration(minutes: minutes[main.rawValue])).font(.title2.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
            Text(main.shortTitle + " · " + main.title).font(.subheadline).foregroundStyle(Palette.body)
        }
        .accessibilityElement(children: .combine)
        ZoneBars(minutes: minutes, names: HeartZone.allCases.map(\.rowTitle))
        if let activity { weekly(activity) }
    }

    /// The zone with the most minutes. Zone 0 is standing around, so it doesn't count.
    private func mainZone(_ minutes: [Double]) -> HeartZone {
        let zones = HeartZone.allCases.filter { $0.rawValue > 0 && $0.rawValue < minutes.count }
        return zones.max { minutes[$0.rawValue] < minutes[$1.rawValue] } ?? .moderate
    }

    private func weekly(_ activity: WeeklyActivity) -> some View {
        let share = min(1, activity.equivalent / WeeklyActivity.recommended)
        return VStack(alignment: .leading, spacing: 6) {
            Hairline()
            HStack {
                Text(tr("Active minutes of the week", "Aktive Minuten der Woche")).foregroundStyle(Palette.body)
                Spacer(minLength: Space.small)
                ShortText("\(HeraFormat.number(activity.equivalent))/\(HeraFormat.number(WeeklyActivity.recommended))").fontWeight(.semibold).foregroundStyle(Palette.text).monospacedDigit()
            }
            .font(.footnote)
            SegmentBar(share: share, tint: Palette.better)
            Text(tr("Minutes from zone 3 on count twice.", "Minuten ab Zone 3 zählen doppelt.")).font(.caption).foregroundStyle(Palette.label)
        }
        .accessibilityElement(children: .combine)
    }

    private var empty: some View {
        Text(tr("No heart rate in these days. Wear your watch and the zones appear by themselves.",
                "In diesen Tagen gibt es keinen Puls. Trag deine Uhr, dann erscheinen die Zonen von selbst."))
            .font(.subheadline).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
    }
}
