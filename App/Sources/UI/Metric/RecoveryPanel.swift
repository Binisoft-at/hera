import SwiftUI
import HeraCore

/// Recovery: last night against the usual nights, signal by signal, plus sleep and how the person feels.
struct RecoveryPanel: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app

    /// In the order of their weight. Oxygen, temperature and breathing only count when they stand out.
    private static let signals: [MetricID] = [.hrv, .sleepingHeartRate, .restingHeartRate, .respiratoryRate, .wristTemperature, .oxygen]

    private var recovery: RecoveryDay { record.recovery }

    var body: some View {
        MetricReasons(card: app.scoreCard(.recovery, in: record), footnote: recovery.pointsLine)
        alerts
        signals
        checkIn
        MetricPanel(tr("Good to know", "Gut zu wissen")) {
            if let frozen { Label { MetricNote(frozen) } icon: { Image(systemName: "snowflake").foregroundStyle(ScoreKind.recovery.ink) } }
            if let note = record.sleepScoreNote { MetricNote(note) }
            MetricNote(EnergyDay.meaning)
        }
    }

    // MARK: Signals

    @ViewBuilder private var signals: some View {
        let shown = Self.signals.filter { app.health.glance($0, on: record.day).value != nil }
        MetricPanel(tr("Signals of the night", "Signale der Nacht"),
                    detail: tr("The green band is your usual range", "Das grüne Band ist dein üblicher Bereich"),
                    info: tr("I compare each value with your own last 60 days, never with other people. A single night outside the band is normal.",
                             "Ich vergleiche jeden Wert mit deinen eigenen letzten 60 Tagen, nie mit anderen Menschen. Eine einzelne Nacht außerhalb des Bandes ist normal.")) {
            if shown.isEmpty {
                Label(record.isNightRunning == true ? tr("They come in the morning.", "Sie kommen am Morgen.")
                    : tr("No signals from this night. They come when you wear a watch or a ring to bed.",
                         "Aus dieser Nacht gibt es keine Signale. Sie kommen, wenn du Uhr oder Ring im Bett trägst."), systemImage: "applewatch")
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
            }
            ForEach(Array(shown.enumerated()), id: \.element) { index, metric in
                if index > 0 { Hairline() }
                SignalRow(metric: metric, day: record.day)
            }
            if record.night?.score.value != nil {
                if !shown.isEmpty { Hairline() }
                SignalRow(metric: .sleepScore, day: record.day)
            }
        }
    }

    // MARK: Alerts

    @ViewBuilder private var alerts: some View {
        if let title = record.body.title, let text = record.body.text {
            notice(title, text, "waveform.path.ecg")
        }
        if let fatigue = record.fatigue {
            notice(fatigue.title, fatigue.text, "battery.25percent")
        }
    }

    private func notice(_ title: String, _ text: String, _ symbol: String) -> some View {
        HeraCard {
            HStack(alignment: .top, spacing: Space.medium) {
                SymbolBadge(symbol: symbol, tint: Palette.info)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(text).font(.subheadline).foregroundStyle(Palette.body)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Check-in

    private var checkIn: some View {
        let answers = app.store.notes[record.day]?.checkIn
        return MetricPanel(tr("How you felt", "Wie du dich gefühlt hast"), detail: tr("Your check-in of the morning", "Deine Angaben vom Morgen")) {
            if let answers, answers.mean != nil {
                ForEach(CheckIn.Item.allCases) { item in
                    if let value = answers[item] { answerRow(item, value) }
                }
                if app.isToday { checkInButton(tr("Change your answers", "Angaben ändern")) }
            } else {
                Text(tr("Your own feeling counts too. It takes ten seconds and always changes the score, even in the afternoon.",
                        "Auch dein Gefühl zählt. Es dauert zehn Sekunden und wirkt immer auf den Wert, auch am Nachmittag."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
                    .fixedSize(horizontal: false, vertical: true)
                if app.isToday { checkInButton(tr("Enter how you feel", "Gefühl eintragen")) }
            }
        }
    }

    private func checkInButton(_ title: String) -> some View {
        Button(title) { app.open(.checkIn) }
            .buttonStyle(.hera)
    }

    private func answerRow(_ item: CheckIn.Item, _ value: Int) -> some View {
        let ends = item.ends
        return HStack(spacing: Space.medium) {
            Text(item.title).font(.subheadline).foregroundStyle(Palette.body)
            Spacer(minLength: Space.small)
            if value == CheckIn.scale.lowerBound || value == CheckIn.scale.upperBound {
                Text(value == CheckIn.scale.lowerBound ? ends.low : ends.high).font(.footnote).foregroundStyle(Palette.label)
            }
            HStack(spacing: Space.small) {
                ForEach(Array(CheckIn.scale), id: \.self) { step in
                    Circle().fill(step <= value ? ScoreKind.recovery.ink : Palette.track).frame(width: 11, height: 11)
                }
            }
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(tr("\(value) of 5", "\(value) von 5"))
    }

    // MARK: Frozen

    /// Only today has something to say here: older days are final.
    private var frozen: String? {
        guard app.isToday, recovery.score.value != nil else { return nil }
        if RecoveryEngine.acceptsLateData(for: record.day, now: Date(), timeZone: record.timeZone) {
            return tr("Your watch may still deliver parts of the night. From noon on the number stays as it is.",
                      "Deine Uhr kann noch Teile der Nacht nachliefern. Ab Mittag bleibt die Zahl, wie sie ist.")
        }
        return tr("The number has stood still since noon. Only your own check-in still changes it.",
                  "Die Zahl steht seit Mittag fest. Nur deine eigenen Angaben ändern sie noch.")
    }
}

/// One signal with its place in the usual range, lying down.
struct SignalRow: View {
    let metric: MetricID
    let day: DayKey
    @Environment(AppModel.self) private var app
    /// One width for all symbols, so the names start below each other.
    @ScaledMetric(relativeTo: .subheadline) private var symbolWidth: CGFloat = 22

    var body: some View {
        let glance = app.health.glance(metric, on: day)
        Button { app.open(.metric(metric)) } label: {
            VStack(alignment: .leading, spacing: Space.small) {
                MetricLine {
                    HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                        Image(systemName: metric.symbol).font(.subheadline).foregroundStyle(Palette.body).frame(width: symbolWidth).accessibilityHidden(true)
                        Text(metric.title).font(.subheadline).foregroundStyle(Palette.body)
                    }
                } number: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                        Text(glance.valueText).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
                        OpensPage()
                    }
                }
                // Without a usual range of its own the word next to it means something else, so the dot stays neutral.
                if let rail = glance.range.rail { SignalRail(position: rail, tone: glance.status == nil ? .quiet : glance.range.tone(metric)) }
                MetricLine {
                    GlanceNote(glance: glance)
                } number: {
                    UsualNote(glance: glance, isRunning: false).monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(Palette.label)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// The rail of the Health Monitor, lying down: low on the left, high on the right, usual in the middle third.
struct SignalRail: View {
    let position: Double
    let tone: RangeTone

    var body: some View {
        let place = CGFloat(min(max(position, 0), 1))
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Rectangle().fill(Palette.better.opacity(0.45)).frame(width: width / 3).offset(x: width / 3)
                Circle()
                    .strokeBorder(tone.color, lineWidth: 3)
                    .background(Circle().fill(Palette.card))
                    .frame(width: 14, height: 14)
                    .offset(x: (width - 14) * place)
            }
            .clipShape(.capsule)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}
