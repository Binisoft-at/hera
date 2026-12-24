import SwiftUI
import HeraCore

/// One part of the Health Score, with everything that went into it.
struct HealthPartPage: View {
    let part: StandingPartID

    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        HeraPage(spacing: Space.section) {
            if app.health.isPreparing {
                MetricPlaceholder()
            } else if let known = app.health.standing?.today?[part], !app.store.person.isTooYoungForHealthScore {
                header(known)
                if !known.measures.isEmpty { ingredients(known) }
                facts(known)
                links(known)
                if !app.health.isMirror {
                    RowCard {
                        HealthSwitch(id: part.rawValue, title: tr("Count this part", "Mitzählen"),
                                     detail: tr("Switched off, it stays here but has no weight.", "Ausgeschaltet bleibt der Teil hier stehen, zählt aber nicht."))
                    }
                }
            } else {
                HeraCard {
                    EmptyHint(hera: .uncertain, symbol: part.symbol, title: tr("Nothing here yet", "Noch nichts da"),
                              message: tr("This part appears together with your Health Score.", "Dieser Teil erscheint zusammen mit deinem Health Score."))
                }
            }
        }
        .navigationTitle(part.title)
        .inlineNavigationTitle()
        .workSign()
        .refreshable { await app.pulledToRefresh() }
    }

    // MARK: The number

    private func header(_ known: StandingPart) -> some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: part.symbol, tint: part.pillar.ink, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Part of \(part.pillar.title)", "Teil von \(part.pillar.title)")).font(.subheadline).foregroundStyle(Palette.label)
                        if let note = known.note(leftOut: app.store.person.health.leftOut) { Text(note).font(.subheadline).foregroundStyle(Palette.body) }
                    }
                    Spacer(minLength: Space.small)
                    if let value = known.value {
                        Text(verbatim: "\(Int(value.rounded()))").font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit().foregroundStyle(Palette.text)
                    }
                }
                .accessibilityElement(children: .combine)
                if let value = known.value { HealthBar(value: value, pillar: part.pillar) }
                if let explanation = explanation(known) {
                    Text(explanation).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                }
                if part == .sleep, known.value == nil, known.source.app == nil, !app.health.isMirror {
                    Button(tr("Enter the night", "Nacht eintragen")) { app.open(.sleepNote(DayKey(Date()))) }.buttonStyle(.hera)
                }
            }
        }
    }

    /// Why the number is another one than in the app it comes from, or why there is none.
    private func explanation(_ known: StandingPart) -> String? {
        switch (known.source.app, part) {
        case (.george?, .fitness):
            tr("Only endurance, strength and regularity from George count here. Sleep, recovery and body values are in other parts already.",
               "Hier zählen nur Ausdauer, Kraft und Regelmäßigkeit aus George. Schlaf, Erholung und Körperwerte stecken schon in anderen Teilen.")
        case (.maria?, .connection) where known.value == nil:
            tr("Maria's number has the people in your life in it already, so they don't count twice.",
               "In Marias Wert stecken die Menschen in deinem Leben schon drin. Deshalb zählen sie hier nicht noch einmal.")
        case (nil, _) where known.value == nil: missing
        default: nil
        }
    }

    private var missing: String {
        switch part {
        case .sleep: tr("Wear a watch or a ring at night, or enter your night yourself.", "Trag nachts Uhr oder Ring, oder trag deine Nacht selbst ein.")
        case .recovery: tr("It needs your pulse at night, from a watch or a ring.", "Dafür brauche ich deinen Puls in der Nacht, von Uhr oder Ring.")
        case .fitness: tr("A few workouts or your VO₂max from the watch are enough to start.", "Ein paar Trainings oder die VO₂max deiner Uhr reichen für den Anfang.")
        case .movement: tr("Your iPhone counts your steps as soon as Hera may read them.", "Dein iPhone zählt deine Schritte, sobald Hera sie lesen darf.")
        case .nutrition: tr("Log what you eat in any food app that writes to Apple Health.", "Trag dein Essen in einer Ernährungs-App ein, die in Apple Health schreibt.")
        case .bodyValues: tr("Your waist, blood pressure or a blood test tell me most here.", "Dein Bauchumfang, dein Blutdruck oder ein Blutbild sagen mir hier am meisten.")
        case .substances: tr("Two answers in the questionnaire are enough.", "Zwei Antworten im Fragebogen reichen.")
        case .wellbeing: tr("Tell me in the check-in how you are, a few evenings are enough.", "Sag mir im Check-in, wie es dir geht. Ein paar Abende reichen.")
        case .stress: tr("I read it from your pulse as soon as you wear a watch or a ring by day.", "Ich lese ihn aus deinem Puls, sobald du tagsüber Uhr oder Ring trägst.")
        case .daylight: tr("Your watch measures it on your way outside.", "Deine Uhr misst es, wenn du draußen unterwegs bist.")
        case .calm, .connection, .nature: tr("A few answers in the journal are enough.", "Ein paar Antworten im Journal reichen.")
        }
    }

    // MARK: What went in

    private func ingredients(_ known: StandingPart) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What went in", "Was hineinzählt"), detail: tr("Each from 0 to 100", "Jeweils von 0 bis 100"))
            RowCard {
                VStack(spacing: 0) {
                    ForEach(known.measures) { measure in
                        if measure.id != known.measures.first?.id { Hairline() }
                        row(measure)
                    }
                }
            }
        }
    }

    private func row(_ measure: HealthMeasure) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(measure.title.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    if let value = measure.valueText { Text(value).font(.footnote).monospacedDigit().foregroundStyle(Palette.label) }
                }
                Spacer(minLength: Space.small)
                Text(verbatim: "\(Int(measure.points.rounded()))").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text)
            }
            HealthBar(value: measure.points, pillar: part.pillar)
        }
        .padding(.vertical, Space.small)
        .accessibilityElement(children: .combine)
    }

    // MARK: Where from and how much

    private func facts(_ known: StandingPart) -> some View {
        RowCard {
            VStack(spacing: 0) {
                ValueRow(title: tr("Comes from", "Kommt von"), value: known.source.app?.name ?? "Hera").frame(minHeight: 44)
                // The number of the row on Fitness that leads here. Hera only takes a part of it, so the big one above is another.
                if part == .fitness, known.source.app == .george, let george = app.health.standing?.fitness {
                    Hairline()
                    ValueRow(title: tr("George's own score", "Georges eigener Wert"), value: "\(george.score)", note: george.band).frame(minHeight: 44)
                }
                if let day = known.source.day, known.value != nil {
                    Hairline()
                    ValueRow(title: tr("As of", "Stand"), value: HeraFormat.relativeDay(day, today: DayKey(Date()))).frame(minHeight: 44)
                }
                Hairline()
                ValueRow(title: tr("Known", "Bekannt"), value: percent(known.coverage), note: tr("Of the last six weeks", "Von den letzten sechs Wochen")).frame(minHeight: 52)
                Hairline()
                ValueRow(title: tr("Weight", "Gewicht"), value: percent(known.share), note: tr("Of the total", "Vom Ganzen")).frame(minHeight: 52)
            }
        }
    }

    private func percent(_ share: Double) -> String { HeraFormat.number(100 * share) + tr("%", "\u{00A0}%") }

    @ViewBuilder private func links(_ known: StandingPart) -> some View {
        let sibling = known.source.app.flatMap { app in app.url.map { (app, $0) } }
        if sibling != nil || part.metric != nil {
            StartCard {
                VStack(spacing: 0) {
                    if let metric = part.metric {
                        Button { app.open(.metric(metric)) } label: { StartRow(symbol: metric.symbol, tint: metric.tint, title: metric.title, detail: tr("Day by day", "Tag für Tag")) }
                            .buttonStyle(.plain)
                    }
                    // On the Mac there is only the copy, and the app is on the iPhone.
                    if let (sibling, url) = sibling, !app.health.isMirror {
                        if part.metric != nil { Hairline().padding(.leading, 48) }
                        Button {
                            openURL(url) { isOpen in
                                if !isOpen { app.toasts.show(tr("\(sibling.name) didn't open", "\(sibling.name) ging nicht auf"), symbol: "exclamationmark.triangle.fill") }
                            }
                        } label: {
                            StartRow(symbol: sibling.symbol, tint: sibling.tint, title: tr("Open \(sibling.name)", "\(sibling.name) öffnen"), trailing: "arrow.up.forward")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
