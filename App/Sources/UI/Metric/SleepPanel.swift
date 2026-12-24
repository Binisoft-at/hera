import SwiftUI
import HeraCore

/// Sleep: the night itself, its stages, how long it was against the need, and what it adds up to over two weeks.
struct SleepPanel: View {
    let record: DayRecord
    @Environment(AppModel.self) private var app

    var body: some View {
        if let night = record.night {
            NightCard(night: night, edit: enterNight)
            SleepAmountCard(night: night)
            SleepStagesCard(night: night)
            MetricReasons(card: app.scoreCard(.sleep, in: record), footnote: night.pointsLine)
            SleepDetailsCard(night: night)
            SleepBankCard(night: night)
            SleepRhythmCard(night: night)
        } else if record.isNightRunning == true {
            HeraCard {
                EmptyHint(symbol: "moon.zzz", title: NoDataReason.nightRunning.text, message: app.scoreCard(.sleep, in: record).summary)
            }
        } else if let inBed = record.inBedOnly {
            HeraCard {
                let from = ClockTime(inBed.start, timeZone: record.timeZone).text, to = ClockTime(inBed.end, timeZone: record.timeZone).text
                EmptyHint(symbol: "bed.double", title: tr("Only in bed: \(from)–\(to)", "Nur im Bett: \(from)–\(to)"),
                          message: enterNight == nil ? inBed.explanation
                              : tr("\(inBed.sourceName) only knows the time in bed. When did you roughly fall asleep and wake up?",
                                   "\(inBed.sourceName) kennt nur die Zeit im Bett. Wann bist du ungefähr eingeschlafen und aufgewacht?"),
                          actionTitle: enterNight == nil ? nil : tr("Confirm the times", "Zeiten bestätigen"), action: enterNight)
            }
        } else {
            HeraCard { nothing }
        }
        naps
        if app.isToday, let plan = app.health.tonight.bedtime { BedtimeCard(plan: plan) }
        if SiblingApps.knows(.serena) { origin }
    }

    /// The Mac only shows what the iPhone worked out, so there is nothing to enter on it.
    private var enterNight: (() -> Void)? {
        guard !app.health.isMirror else { return nil }
        return { app.open(.sleepNote(record.day)) }
    }

    @ViewBuilder private var nothing: some View {
        let title = tr("No sleep recorded", "Kein Schlaf aufgezeichnet"), action = tr("Enter the night", "Nacht eintragen")
        if let enterNight, app.health.hasBeenAsked {
            EmptyHint(symbol: "bed.double", title: title,
                      message: tr("Wear a watch or ring in bed, let a sleep app write to Apple Health, or enter the night yourself.",
                                  "Trag eine Uhr oder einen Ring im Bett, lass eine Schlaf-App in Apple Health schreiben, oder trag die Nacht selbst ein."),
                      actionTitle: action, action: enterNight)
        } else {
            MetricSourceHint(title: title, symbol: "bed.double",
                             source: tr("Wear your watch to bed or let a sleep app write to Apple Health.",
                                        "Trag deine Uhr im Bett oder lass eine Schlaf-App in Apple Health schreiben."))
            if let enterNight {
                Button(action, action: enterNight).font(.subheadline.weight(.medium)).buttonStyle(.borderless).tint(Palette.accent).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    @ViewBuilder private var naps: some View {
        if !record.naps.isEmpty {
            MetricPanel(tr("Naps", "Nickerchen"), detail: tr("They count towards the next night", "Sie zählen zur nächsten Nacht")) {
                ForEach(record.naps, id: \.start) { nap in
                    let from = ClockTime(nap.start, timeZone: record.timeZone).text, to = ClockTime(nap.end, timeZone: record.timeZone).text
                    MetricLink(metric: .napMinutes, title: "\(from)–\(to)", value: HeraFormat.duration(minutes: nap.asleepMinutes), spokenTitle: tr("\(from) to \(to)", "\(from) bis \(to)"))
                }
            }
        }
    }

    /// The number is Serena's, and the page says so. The Mac knows it from the nights the iPhone sent.
    private var origin: some View {
        let night = record.night, formula = app.health.serenasFormula, isDelivering = formula != nil
        let words = night?.origin(stand: night?.serena?.takenAt.startText ?? "", isDelivering: isDelivering) ?? SleepNight.origin(isDelivering: isDelivering)
        return HeraCard {
            HStack(alignment: .top, spacing: Space.medium) {
                SymbolBadge(symbol: "moon.zzz.fill", tint: ScoreKind.sleep.ink)
                VStack(alignment: .leading, spacing: 4) {
                    Text(words.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                    Text(words.text).font(.subheadline).foregroundStyle(Palette.body)
                    if let note = night?.formulaNote(newest: formula ?? SerenaFile.knownFormula) {
                        Text(note).font(.subheadline).foregroundStyle(Palette.body)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The hypnogram with the times of the night above it.
private struct NightCard: View {
    let night: SleepNight
    /// Opens the sheet for the person's own times. nil where nothing can be entered.
    let edit: (() -> Void)?
    @Environment(AppModel.self) private var app

    var body: some View {
        MetricPanel(tr("The night", "Die Nacht"), detail: source) {
            HypnogramChart(parts: night.spans.map { HypnogramChart.Part(start: $0.start, end: $0.end, stage: $0.stage) }, timeZone: night.timeZone,
                           amounts: amounts, facts: facts)
            if night.chartDiffers {
                MetricNote(tr("The chart shows what your device recorded. The times and the amount of sleep come from Serena.", "Das Diagramm zeigt, was dein Gerät aufgezeichnet hat. Uhrzeiten und Schlafdauer kommen von Serena."))
            }
            if let edit, let editTitle {
                Button(editTitle, action: edit)
                    .font(.footnote.weight(.medium))
                    .buttonStyle(.borderless)
                    .tint(Palette.accent)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                    // Easy to hit, without an empty strip at the end of the card.
                    .padding(.vertical, -Space.small)
            }
        }
    }

    /// Serena's nights are changed in Serena.
    private var editTitle: String? {
        guard night.serena == nil else { return nil }
        if night.usesNote { return tr("Edit", "Bearbeiten") }
        return night.latencyMinutes == nil ? tr("Add lights out", "Licht aus ergänzen") : nil
    }

    private var facts: [Stat] {
        let sleep = [Stat(.fellAsleep, time(night.fellAsleep), metric: .bedtime), Stat(.wokeUp, time(night.wokeUp), metric: .wakeTime)]
        guard night.knowsTimeInBed else { return sleep }
        return sleep + [Stat(.inBed, HeraFormat.duration(minutes: night.inBedMinutes), metric: .timeInBed)]
    }

    private func time(_ date: Date) -> String { ClockTime(date, timeZone: night.timeZone).text }

    private var amounts: [SleepStageKind: Double] {
        var amounts: [SleepStageKind: Double] = [:]
        amounts[.awake] = night.awakeMinutes
        if let stages = night.stages {
            (amounts[.rem], amounts[.core], amounts[.deep]) = (stages.remMinutes, stages.coreMinutes, stages.deepMinutes)
        } else {
            amounts[.unspecified] = night.asleepMinutes
        }
        return amounts
    }

    private var source: String? {
        if let serena = night.serena, serena.isAlone { return serena.isDiary ? tr("From your diary in Serena", "Aus deinem Tagebuch in Serena") : tr("From Serena", "Von Serena") }
        guard let name = night.sourceName else { return tr("From your own times", "Aus deinen eigenen Zeiten") }
        return tr("Recorded by \(name)", "Aufgezeichnet von \(name)")
    }
}

/// Asleep against the need, and what the need is made of.
private struct SleepAmountCard: View {
    let night: SleepNight
    @Environment(AppModel.self) private var app

    private var need: Double { Double(night.need.totalMinutes) }
    private var gap: Double { night.asleepMinutes - need }

    var body: some View {
        MetricPanel(tr("Asleep and needed", "Geschlafen und gebraucht"), info: SleepAbout.need) {
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                Text(HeraFormat.duration(minutes: night.asleepMinutes))
                    .font(.title2.weight(.semibold)).fontDesign(.rounded).foregroundStyle(Palette.text).monospacedDigit()
                ShortText("/ " + HeraFormat.duration(minutes: need), spoken: tr("of \(HeraFormat.duration(minutes: need))", "von \(HeraFormat.duration(minutes: need))"))
                    .font(.subheadline).foregroundStyle(Palette.label)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            MetricAmountBar(value: night.asleepMinutes, end: max(need, night.asleepMinutes), tint: ScoreKind.sleep.ink)
            MetricNote(sentence)
            Hairline()
            SleepNeedRows(need: night.need)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(night.need.summary)
            Hairline()
            MetricLink(metric: .sleepNeed, value: HeraFormat.duration(minutes: need))
        }
    }

    private var sentence: String {
        let text = HeraFormat.duration(minutes: abs(gap))
        if abs(gap) < 5 { return tr("Just what you needed.", "Genau, was du gebraucht hast.") }
        return gap < 0 ? tr("\(text) less than you needed.", "\(text) weniger, als du gebraucht hast.")
            : tr("\(text) more than you needed.", "\(text) mehr, als du gebraucht hast.")
    }
}

/// The parts of the need as a small sum. The total belongs right below.
private struct SleepNeedRows: View {
    let need: SleepNeedParts
    /// Says where each part comes from.
    var explains = false

    var body: some View {
        VStack(alignment: .leading, spacing: explains ? Space.medium : Space.small) {
            ForEach(need.parts) { part in
                VStack(alignment: .leading, spacing: 2) {
                    MetricLine {
                        Text(part.kind.title).foregroundStyle(Palette.body)
                    } number: {
                        Text(amount(part)).fontWeight(.medium).foregroundStyle(Palette.text).monospacedDigit()
                    }
                    .font(.subheadline)
                    if explains { MetricNote(need.explanation(of: part.kind)) }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func amount(_ part: SleepNeedParts.Part) -> String {
        let text = HeraFormat.duration(minutes: Double(abs(part.minutes)))
        if part.kind == .base { return text }
        return (part.minutes < 0 ? "−" : "+") + text
    }
}

/// The need alone, for its own page.
struct SleepNeedCard: View {
    let night: SleepNight

    var body: some View {
        MetricPanel(tr("How it adds up", "So setzt er sich zusammen"), info: SleepAbout.need) {
            SleepNeedRows(need: night.need, explains: true)
            if night.need.parts.count > 1 {
                Hairline()
                ValueRow(title: tr("Together", "Zusammen"), value: HeraFormat.duration(minutes: Double(night.need.totalMinutes)))
            }
        }
    }
}

/// Deep, REM, core and awake: minutes, share, the healthy range and the person's own usual.
struct SleepStagesCard: View {
    let night: SleepNight
    @Environment(AppModel.self) private var app
    @Environment(\.openMetric) private var openMetric

    private static let stages: [(stage: SleepStageKind, metric: MetricID)] = [
        (.deep, .deepMinutes), (.rem, .remMinutes), (.core, .coreMinutes),
    ]

    var body: some View {
        if let stages = night.stages {
            MetricPanel(tr("Stages", "Schlafphasen"), detail: tr("The band is the healthy share", "Das Band ist der gesunde Anteil"),
                        info: tr("A watch guesses stages from movement and heart rate. Single nights are rough, a few weeks say more.",
                                 "Eine Uhr schätzt Schlafphasen aus Bewegung und Puls. Einzelne Nächte sind ungenau, ein paar Wochen sagen mehr.")) {
                ForEach(Self.stages, id: \.metric) { item in
                    row(item.stage, item.metric, minutes(item.stage, stages), stages)
                    Hairline()
                }
                MetricLink(metric: .awakeMinutes, value: night.awakeMinutes.map { HeraFormat.duration(minutes: $0) } ?? "–", note: awakeNote.short, spokenNote: awakeNote.spoken)
                if let minutes = stages.minutesToREM {
                    Hairline()
                    ValueRow(title: tr("First REM after", "1. REM nach"), value: HeraFormat.duration(minutes: minutes),
                             spokenTitle: tr("First REM sleep after", "Erster REM-Schlaf nach"))
                }
            }
        } else {
            HeraCard {
                // Serena can have seen stages that never reached this device.
                MetricNote(night.quality(.depth) == nil
                    ? tr("Your device recorded no sleep stages this night. Deep and REM sleep then don't count, and the other parts share their points.",
                         "Dein Gerät hat in dieser Nacht keine Schlafphasen aufgezeichnet. Tief- und REM-Schlaf zählen dann nicht, die anderen Teile teilen sich die Punkte.")
                    : tr("I have no sleep stages for this night.", "Für diese Nacht habe ich keine Schlafphasen."))
            }
        }
    }

    private func minutes(_ stage: SleepStageKind, _ stages: SleepStages) -> Double {
        switch stage {
        case .deep: stages.deepMinutes
        case .rem: stages.remMinutes
        default: stages.coreMinutes
        }
    }

    private func row(_ stage: SleepStageKind, _ metric: MetricID, _ minutes: Double, _ stages: SleepStages) -> some View {
        let share = stages.share(of: stage) ?? 0, healthy = stages.healthyRange(of: stage), isOpen = openMetric == metric
        return Button { app.open(.metric(metric)) } label: {
            VStack(alignment: .leading, spacing: Space.small) {
                MetricLine {
                    HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                        Circle().fill(HypnogramChart.color(stage)).frame(width: 9, height: 9)
                        Text(stage.title).foregroundStyle(Palette.body)
                    }
                } number: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                        Text(HeraFormat.duration(minutes: minutes)).fontWeight(.semibold).foregroundStyle(Palette.text).monospacedDigit()
                        Text(percent(share)).foregroundStyle(Palette.label).monospacedDigit()
                        if !isOpen { OpensPage() }
                    }
                }
                .font(.subheadline)
                MetricAmountBar(value: share, end: 80, tint: HypnogramChart.color(stage), target: healthy, height: 9)
                MetricLine {
                    if let healthy {
                        Text("\(StatSign.healthy.inline) \(span(healthy))").accessibilityLabel(tr("Healthy: \(span(healthy))", "Gesund: \(span(healthy))"))
                    }
                } number: {
                    // The same number as on the stage's own page.
                    UsualNote(glance: app.health.glance(metric, on: night.day), isRunning: false)
                }
                .font(.caption)
                .foregroundStyle(Palette.label)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isOpen)
        .accessibilityElement(children: .combine)
    }

    private func percent(_ value: Double) -> String {
        let number = HeraFormat.number(value)
        return tr("\(number)%", "\(number)\u{00A0}%")
    }

    private func span(_ range: ClosedRange<Double>) -> String {
        HeraFormat.number(range.lowerBound) + "–" + percent(range.upperBound)
    }

    private var awakeNote: (short: String, spoken: String) {
        guard let count = night.awakenings else { return ("–", tr("Not measured", "Nicht gemessen")) }
        return (tr("\(count)× awake", "\(count)× wach"), count == 1 ? tr("Once awake", "Einmal wach") : tr("\(count) times awake", "\(count)-mal wach"))
    }
}
