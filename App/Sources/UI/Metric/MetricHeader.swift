import SwiftUI
import HeraCore

/// Day, big number, one word and one sentence. Swiping sideways changes the day, like the arrows do.
struct MetricHeader: View {
    let metric: MetricID
    /// What the metric adds to the Biological Age or takes away. nil when it doesn't count there.
    var years: Double?
    /// Scrolls to the card that explains the years.
    var showAge: () -> Void = {}

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 54

    private var glance: MetricGlance { app.health.glance(metric, on: app.day) }

    private var card: ScoreCard? {
        guard let kind = metric.scoreKind, let record = app.health.record(app.day) else { return nil }
        return record.card(kind)
    }

    var body: some View {
        let glance = glance, card = card
        VStack(alignment: .leading, spacing: Space.medium) {
            MetricDayStepper()
            // Side by side, or below each other with very large text.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                    number(glance)
                    Spacer(minLength: Space.small)
                    difference(glance, .trailing)
                }
                VStack(alignment: .leading, spacing: Space.small) {
                    number(glance)
                    difference(glance, .leading)
                }
            }
            words(glance, card)
            if let summary = card?.summary, !summary.isEmpty {
                Text(summary.keepingTimes)
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .contentShape(.rect)
        .simultaneousGesture(swipe)
        .animation(reduceMotion ? nil : .snappy, value: app.day)
    }

    // MARK: Number

    private func number(_ glance: MetricGlance) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(metric.text(glance.value, withUnit: false))
                .font(.system(size: numberSize, weight: .semibold, design: .rounded))
                .foregroundStyle(glance.value == nil ? Palette.label : Palette.text)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if glance.value != nil, !unit.isEmpty {
                Text(unit).font(.title3.weight(.medium)).foregroundStyle(Palette.label)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.title)
        .accessibilityValue((glance.value == nil ? tr("No data", "Keine Daten") : glance.valueText) + ", " + spokenDay(glance))
    }

    /// A number is never read out without its day.
    private func spokenDay(_ glance: MetricGlance) -> String {
        HeraFormat.relativeDay((glance.value == nil ? nil : glance.day) ?? app.day, today: DayKey(Date()))
    }

    /// Times and durations carry their unit themselves.
    private var unit: String {
        switch metric.info.format {
        case .number, .signed: metric.isHoursAsTime ? "" : metric.shownUnit
        case .duration, .clock: ""
        }
    }

    /// Numbers that still move today: comparing them with whole days would always look low.
    private var isRunning: Bool {
        app.isToday && metric.info.movesAllDay
    }

    @ViewBuilder private func difference(_ glance: MetricGlance, _ side: HorizontalAlignment) -> some View {
        if isRunning {
            VStack(alignment: side, spacing: 2) {
                if glance.value != nil { ShortText(tr("so far", "bisher"), spoken: tr("So far today", "Heute bisher")).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.body) }
                UsualNote(glance: glance, isRunning: true).font(.caption).foregroundStyle(Palette.label)
            }
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        } else if glance.usualText != nil, let delta = MetricDelta(glance) {
            VStack(alignment: side, spacing: 2) {
                DeltaLabel(delta: delta).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.body)
                UsualNote(glance: glance, isRunning: false).font(.caption).foregroundStyle(Palette.label)
            }
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Words

    @ViewBuilder private func words(_ glance: MetricGlance, _ card: ScoreCard?) -> some View {
        let word = word(glance, card), note = note(glance, card)
        if let years, word == nil, note == nil {
            agePill(years)
        } else if let years {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.small) {
                    status(word, note)
                    Spacer(minLength: Space.small)
                    agePill(years)
                }
                VStack(alignment: .leading, spacing: Space.small) {
                    status(word, note)
                    agePill(years)
                }
            }
        } else {
            status(word, note)
        }
    }

    @ViewBuilder private func status(_ word: Word?, _ note: Text?) -> some View {
        if word != nil || note != nil {
            HStack(spacing: Space.small) {
                if let word { Pill(text: word.text, symbol: word.symbol, tint: word.tint).accessibilityElement(children: .ignore).accessibilityLabel(word.spoken) }
                if let note { note.font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    private func agePill(_ years: Double) -> some View {
        Button(action: showAge) {
            Pill(text: tr("Age: \(BioTexts.years(years))", "Alter: \(BioTexts.years(years))"), symbol: YearsText.symbol(years) == nil ? "equal" : nil, tint: YearsText.color(years))
                .monospacedDigit()
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Easy to hit, but not higher than the word beside it.
        .padding(.vertical, -10)
        .accessibilityLabel(tr("In your Biological Age: \(BioTexts.years(years))", "In deinem biologischen Alter: \(BioTexts.years(years))"))
        .accessibilityHint(tr("Goes to the card that explains it", "Springt zur Karte, die es erklärt"))
    }

    private struct Word {
        var text: String
        var symbol: String?
        var tint: Color
        var spoken: String
    }

    private func word(_ glance: MetricGlance, _ card: ScoreCard?) -> Word? {
        if let card { return card.word.isEmpty ? nil : Word(text: card.word, tint: metric.tint, spoken: card.word) }
        guard metric.scoreKind == nil else { return nil }
        return app.word(glance).map { Word(text: $0.text, symbol: $0.symbol, tint: $0.tone.color, spoken: $0.spoken) }
    }

    private func note(_ glance: MetricGlance, _ card: ScoreCard?) -> Text? {
        if glance.value == nil, app.health.isPreparing { return Text(tr("I am still calculating", "Ich rechne noch")) }
        if let card {
            // Said once is enough: "so far" stands next to the number, and the sentence below counts what is still missing.
            switch card.result.state {
            case .provisional where isRunning: return nil
            case .tooEarly where card.kind == .nutrition && !card.summary.isEmpty: return nil
            default:
                // Without a watch "nothing recorded" would leave out what is missing. For a night the card below asks.
                let missing = card.kind == .sleep ? nil : app.reachWord(card.kind, card.result.state)
                return (missing ?? card.stateText).map { Text($0).accessibilityLabel(HeraFormat.spoken($0)) }
            }
        }
        if glance.value == nil { return Text(tr("No data on this day", "Keine Daten an diesem Tag")) }
        guard glance.isOlder, let day = glance.day else { return nil }
        let today = DayKey(Date()), text = HeraFormat.relativeDay(day, today: today)
        // "gestern" in the middle of a line, "Dienstag" and "3. Mai" as they are.
        let place = today - day < 2 ? text.lowercased() : text
        return Text("\(StatSign.last.inline) \(place)").accessibilityLabel(tr("Last value: \(place)", "Letzter Wert: \(place)"))
    }

    // MARK: Swipe

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 28).onEnded { drag in
            let width = drag.translation.width, height = drag.translation.height
            guard abs(width) > 60, abs(width) > abs(height) * 1.8 else { return }
            withAnimation(reduceMotion ? nil : .snappy) { app.move(byDays: width < 0 ? 1 : -1) }
        }
    }
}

/// ‹ Today ›. The day in the middle opens the calendar.
struct MetricDayStepper: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            arrow("chevron.left", tr("Day before", "Tag davor"), -1)
            Button { app.open(.dayPicker) } label: {
                VStack(spacing: 1) {
                    Text(HeraFormat.relativeDay(app.day, today: DayKey(Date())))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.text)
                    if app.day >= DayKey(Date()) - 6 {
                        Text(HeraFormat.day(app.day)).font(.caption).foregroundStyle(Palette.label)
                    }
                }
                .frame(minWidth: 110, minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Opens the calendar", "Öffnet den Kalender"))
            arrow("chevron.right", tr("Day after", "Tag danach"), 1)
                .disabled(app.isToday)
                .opacity(app.isToday ? 0.35 : 1)
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: app.day)
    }

    private func arrow(_ symbol: String, _ label: String, _ days: Int) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { app.move(byDays: days) }
        } label: {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(Palette.body)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
