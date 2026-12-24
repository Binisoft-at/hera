import SwiftUI
import HeraCore

/// The page of the Health Score: how things stand, how that has moved, what would help next, and what every number is made of.
struct HealthPanel: View {
    @Environment(AppModel.self) private var app
    /// The line in the chart: the total or one of its parts.
    @State private var line = MetricID.healthScore

    /// Once for all parts, so nobody reads "Stress 88" as a high stress.
    static var whatPointsAre: String { tr("Points from six weeks, more is better", "Punkte aus sechs Wochen, mehr ist besser") }

    var body: some View {
        if app.health.isPreparing {
            MetricPlaceholder()
        } else {
            if isTooYoung { young } else if let history = app.health.standing, let standing = history.today { numbers(history, standing) } else { nothing }
            MetricGuideSections(metric: .healthScore)
            MetricMethod(metric: .healthScore)
            MetricFooter()
        }
    }

    private var person: Person { app.store.person }
    private var isTooYoung: Bool { person.isTooYoungForHealthScore }

    // MARK: With numbers

    @ViewBuilder private func numbers(_ history: HealthHistory, _ standing: HealthStanding) -> some View {
        #if os(macOS)
        HStack(alignment: .top, spacing: Space.section) {
            HealthHero(history: history, standing: standing).frame(width: 260)
            trend(history)
        }
        #else
        HealthHero(history: history, standing: standing)
        #endif
        BuddyNote(screen: .health)
        #if !os(macOS)
        trend(history)
        #endif
        HealthStepsCard(steps: history.steps)
        // Without a total this is what helps most.
        if standing.value == nil { HealthMissing(standing: standing) }
        SectionTitle(tr("What went in", "Was hineinzählt"), detail: Self.whatPointsAre)
        ForEach(HealthPillar.allCases) { pillar in
            if let known = standing[pillar] { PillarCard(standing: known, isLeftOut: person.health.leftOut.contains(pillar.rawValue)) }
        }
        if standing.value != nil { HealthMissing(standing: standing) }
    }

    private func trend(_ history: HealthHistory) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            ChipRow(items: MetricID.healthScore.family, selection: $line, title: { $0 == .healthScore ? tr("Total", "Gesamt") : $0.title },
                    symbol: { $0 == .healthScore ? nil : $0.symbol })
                .contentMargins(.horizontal, Space.page - Space.large, for: .scrollContent)
                .padding(.horizontal, -Space.page)
            MetricHistoryCard(metric: line)
            StandingChanges(changes: Array(history.strongestChanges.prefix(3)))
        }
    }

    // MARK: Without

    private var young: some View {
        HeraCard {
            EmptyHint(symbol: MetricID.healthScore.symbol, title: tr("Made for adults", "Für Erwachsene gemacht"),
                      message: tr("The Health Score begins at 18. Your day scores work for you as always.", "Den Health Score gibt es ab 18. Deine Tageswerte gelten für dich wie immer."))
        }
    }

    @ViewBuilder private var nothing: some View {
        HeraCard {
            if person.profile.birthDay == nil, !app.health.isMirror {
                EmptyHint(hera: .uncertain, symbol: "birthday.cake", title: tr("How old are you?", "Wie alt bist du?"),
                          message: tr("Your fitness and your steps are compared with your age, so I need your birthday first.",
                                      "Deine Fitness und deine Schritte vergleiche ich mit deinem Alter. Dafür brauche ich zuerst dein Geburtsdatum."),
                          actionTitle: tr("Enter birthday", "Geburtsdatum eintragen")) { app.open(.profile) }
            } else {
                EmptyHint(hera: .uncertain, symbol: MetricID.healthScore.symbol, title: tr("Nothing here yet", "Noch nichts da"),
                          message: app.health.isMirror ? tr("Your iPhone works it out and sends it here.", "Dein iPhone rechnet ihn aus und schickt ihn hierher.")
                              : tr("It appears as soon as I know your nights and your days a little.", "Er erscheint, sobald ich deine Nächte und Tage ein wenig kenne."))
            }
        }
    }
}

extension Person {
    var isTooYoungForHealthScore: Bool { profile.age(on: DayKey(Date())).map { Double($0) < BioAgeEngine.minimumAge } ?? false }
}

// MARK: - At the top

/// The ring with its three parts, on the page itself and not in a card. Each part leads to its own page.
struct HealthHero: View {
    let history: HealthHistory
    let standing: HealthStanding

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: Space.large) {
            Text(tr("How things stand", "So steht es gerade")).font(.subheadline).foregroundStyle(Palette.label)
            HealthRing(body: standing[.body]?.value, mind: standing[.mind]?.value, soul: standing[.soul]?.value, value: nil, size: 232, line: 20)
                .overlay { middle }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(MetricID.healthScore.title)
                .accessibilityValue(spoken)
            if standing.value == nil { waiting } else if standing.confidence == .low { rough }
            pillars
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var middle: some View {
        if let value = standing.value, let word = standing.word {
            VStack(spacing: 0) {
                Text(verbatim: "\(Int(value.rounded()))").font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                Text(word.title).font(.title3.weight(.semibold))
                if let change {
                    HStack(spacing: 4) {
                        DeltaLabel(delta: change)
                        Text(tr("· 28 d", "· 28 T"))
                    }
                    .font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(Palette.label)
                    .padding(.top, 4)
                }
            }
            .foregroundStyle(Palette.text)
            // The ring doesn't grow with the text.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        } else {
            Image(systemName: MetricID.healthScore.symbol).font(.system(size: 44, weight: .light)).foregroundStyle(Palette.label)
        }
    }

    /// Below one and a half points nothing has really moved.
    private var change: MetricDelta? { history.change.flatMap { abs($0) >= 1.5 ? .comparedWithBefore($0, .healthScore) : nil } }

    private var spoken: String {
        let numbers = HealthRing.spoken(body: standing[.body]?.value, mind: standing[.mind]?.value, soul: standing[.soul]?.value, value: standing.value)
        guard let change else { return numbers }
        let points = HeraFormat.number(abs(change.difference))
        return numbers + ", " + (change.difference > 0 ? tr("up \(points) in four weeks", "\(points) mehr als vor vier Wochen")
            : tr("down \(points) in four weeks", "\(points) weniger als vor vier Wochen"))
    }

    private var waiting: some View {
        VStack(spacing: 4) {
            Text(history.waitingText).font(.headline).foregroundStyle(Palette.text)
            Text(tr("The parts I know already are in the ring.", "Die Teile, die ich schon kenne, sind im Ring.")).font(.subheadline).foregroundStyle(Palette.label)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    private var rough: some View {
        Text(tr("Still a rough picture. It gets sharper with everything I learn.", "Noch ein grobes Bild. Mit allem, was dazukommt, wird es schärfer."))
            .font(.footnote).foregroundStyle(Palette.label).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private var pillars: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.small)) : AnyLayout(HStackLayout(spacing: Space.small))
        return layout {
            ForEach(HealthPillar.allCases) { pillar in
                Button { app.open(.metric(pillar.metric)) } label: { chip(pillar) }
                    .pressable()
                    .accessibilityLabel(pillar.title)
                    .accessibilityValue(standing[pillar]?.value.map { "\(Int($0.rounded()))" } ?? tr("No number yet", "Noch keine Zahl"))
            }
        }
    }

    private func chip(_ pillar: HealthPillar) -> some View {
        let value = standing[pillar]?.value
        return VStack(spacing: 2) {
            Label(pillar.title, systemImage: pillar.symbol)
                .font(.footnote.weight(.medium)).foregroundStyle(pillar.ink).lineLimit(1).minimumScaleFactor(0.8)
            Text(verbatim: value.map { "\(Int($0.rounded()))" } ?? "–").font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(value == nil ? Palette.label : Palette.text)
        }
        .padding(.vertical, Space.small)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
    }
}

extension HealthHistory {
    /// Instead of a total.
    var waitingText: String {
        switch daysToGo {
        case 1?: tr("1 day to go", "Noch 1 Tag")
        case let days?: tr("\(days) days to go", "Noch \(days) Tage")
        case nil: tr("Still learning", "Ich lerne noch")
        }
    }
}

// MARK: - What moved it

/// The parts that moved the total the most in four weeks. An arrow says the direction, no colour says whether it was good.
private struct StandingChanges: View {
    let changes: [StandingChange]

    var body: some View {
        if !changes.isEmpty {
            RowCard {
                VStack(alignment: .leading, spacing: 0) {
                    Text(tr("Since four weeks ago", "Seit vier Wochen")).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                    ForEach(changes) { change in
                        ValueRow(title: change.id.title, value: HeraFormat.signed(change.points, decimals: 1), symbol: change.id.symbol, tint: change.id.pillar.ink)
                            .frame(minHeight: 44)
                    }
                    Text(tr("Points in the Health Score", "Punkte im Health Score")).font(.caption).foregroundStyle(Palette.label)
                }
            }
        }
    }
}
