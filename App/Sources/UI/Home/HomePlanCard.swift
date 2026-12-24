import SwiftUI
import HeraCore

/// What the running programs planned for the day: tick it off here, or start a session.
struct HomePlanCard: View {
    @Environment(AppModel.self) private var app
    @State private var showsAll = false

    private static let limit = 5

    var body: some View {
        let agenda = app.agenda(on: app.day)
        if !agenda.items.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(title, detail: progress(agenda)?.short, spokenDetail: progress(agenda)?.spoken, actionTitle: tr("Programs", "Programme")) { app.open(.programs) }
                list(agenda)
                paused(agenda)
                OwnSessionsDone(day: app.day)
            }
        } else if app.isToday || app.store.ownSessions.contains(where: { $0.day == app.day }) {
            HomeSection(title: title) {
                paused(agenda)
                OwnSessionsDone(day: app.day)
                // A program that reached its last day is over, even if nobody closed it.
                if app.isToday {
                    if !app.store.programs.contains(where: \.isGoingOn) { invitation } else if !agenda.days.contains(where: \.isPaused) { free }
                }
            }
        }
    }

    private var title: String { app.isToday ? HomeCard.plan.title : tr("Plan for the day", "Plan für den Tag") }

    private func progress(_ agenda: Agenda) -> (short: String, spoken: String)? {
        let all = agenda.counted.count
        guard all > 0 else { return nil }
        let isDone = agenda.doneCount == all
        return ("\(agenda.doneCount)/\(all)" + (isDone ? " ✓" : ""),
                isDone ? tr("All \(all) done", "Alle \(all) erledigt") : tr("\(agenda.doneCount) of \(all) done", "\(agenda.doneCount) von \(all) erledigt"))
    }

    private func list(_ agenda: Agenda) -> some View {
        let items = shown(agenda.items)
        return HeraCard(padding: 0) {
            VStack(spacing: 0) {
                if agenda.counted.count > 1 {
                    SegmentBar(share: Double(agenda.doneCount) / Double(agenda.counted.count), tint: Palette.better, segments: min(agenda.counted.count, 20))
                        .padding(.horizontal, Space.large)
                        .padding(.top, Space.large)
                        .padding(.bottom, 4)
                }
                ForEach(items) { item in
                    if item.id != items.first?.id { Hairline().padding(.leading, 60) }
                    // The tick has a margin of its own, so the words start where the line above them does.
                    PlanRow(item: item).padding(.leading, 4).padding(.trailing, Space.large).padding(.vertical, 4)
                }
                if agenda.items.count > Self.limit {
                    Hairline().padding(.leading, 60)
                    MoreButton(isOpen: showsAll) { showsAll.toggle() }
                }
            }
            .padding(.vertical, 4)
        }
        .animation(.snappy, value: agenda.doneCount)
    }

    /// Closed, the card shows what is still to do; what is done or left out makes room for it.
    private func shown(_ items: [PlannedItem]) -> [PlannedItem] {
        guard !showsAll, items.count > Self.limit else { return items }
        let open = items.filter { $0.state == .open || $0.state == .partly }
        let rest = items.filter { $0.state != .open && $0.state != .partly }
        let first = open.prefix(Self.limit).map(\.id), filling = rest.suffix(max(0, Self.limit - open.count)).map(\.id)
        let chosen = Set(first).union(filling)
        return items.filter { chosen.contains($0.id) }
    }

    @ViewBuilder private func paused(_ agenda: Agenda) -> some View {
        let names = agenda.days.filter(\.isPaused).compactMap { agenda.titles[$0.program] }
        if !names.isEmpty {
            let list = names.joined(separator: ", ")
            Label(tr("Paused: \(list)", "Pausiert: \(list)"), systemImage: "pause.circle").font(.footnote).foregroundStyle(Palette.label)
        }
    }

    private var invitation: some View {
        HeraCard {
            EmptyHint(symbol: "checklist", title: tr("No program is running", "Gerade läuft kein Programm"),
                      message: tr("Pick one for sleep, movement or calm, or bring your own from another AI.",
                                  "Such dir eines für Schlaf, Bewegung oder Ruhe aus oder hol dir ein eigenes von einer anderen KI."),
                      actionTitle: tr("Choose a program", "Programm wählen")) { app.open(.programs) }
        }
    }

    private var free: some View {
        HeraCard {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "leaf", tint: Palette.better, size: 36)
                Text(tr("Nothing planned today. Enjoy the free day.", "Heute steht nichts am Plan. Genieß den freien Tag."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// "Show all" and "Show less" at the end of a card. No number: the title already counts, and what it counts is less than all rows.
struct MoreButton: View {
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button { withAnimation(.snappy) { action() } } label: {
            HStack(spacing: 4) {
                Text(isOpen ? tr("Show less", "Weniger zeigen") : tr("Show all", "Alle zeigen"))
                Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Palette.accent)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// MARK: Tonight

/// When to wind down and turn off the light, and until when a coffee is fine.
struct TonightCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.isToday {
            HomeSection(title: app.health.tonight.bedtime?.title(now: Date()) ?? HomeCard.tonight.title) {
                if let plan = app.health.tonight.bedtime { card(plan) } else { learning }
            }
        }
    }

    private func card(_ plan: BedtimePlan) -> some View {
        Button { app.open(.metric(.sleepScore)) } label: {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    HStack(alignment: .center, spacing: Space.medium) {
                        SymbolBadge(symbol: "lightbulb.slash", tint: ScoreKind.sleep.ink, size: 44)
                        Text(time(plan.lightsOut, plan)).font(.system(.largeTitle, design: .rounded).weight(.semibold)).foregroundStyle(Palette.text)
                            .accessibilityLabel(tr("Lights out", "Licht aus") + " " + time(plan.lightsOut, plan))
                        Spacer(minLength: Space.small)
                        let wake = plan.hasAlarm ? StatSign.alarm : .wakeUp
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            StatMark(sign: wake).font(.subheadline).foregroundStyle(Palette.label)
                            Text(time(plan.wake, plan)).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(wake.spoken + " " + time(plan.wake, plan))
                    }
                    .monospacedDigit()
                    VStack(spacing: 0) {
                        ValueRow(title: tr("Wind down", "Runterkommen"), value: time(plan.windDown, plan), symbol: "moon.haze.fill", tint: ScoreKind.sleep.ink,
                                 spokenTitle: tr("Wind down from", "Runterkommen ab"))
                        ValueRow(title: MetricID.sleepNeed.title, value: HeraFormat.duration(minutes: Double(plan.need.totalMinutes)), symbol: "bed.double.fill", tint: ScoreKind.sleep.ink)
                        if let caffeine = app.health.tonight.caffeine {
                            ValueRow(title: tr("Last coffee", "Letzter Kaffee"), value: caffeine.lastCoffeeText(now: Date()), symbol: "cup.and.saucer.fill", tint: ScoreKind.energy.ink)
                        }
                    }
                    if let hint { Text(hint).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true) }
                }
                .multilineTextAlignment(.leading)
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
    }

    private func time(_ date: Date, _ plan: BedtimePlan) -> String { ClockTime(date, timeZone: plan.timeZone).text }

    /// After the planned time, what is still possible; otherwise a word on caffeine when it matters.
    private var hint: String? {
        let tonight = app.health.tonight
        if let late = tonight.bedtime?.lateHint(now: Date()) { return late }
        guard let caffeine = tonight.caffeine, caffeine.total > 0 else { return nil }
        return caffeine.limitText ?? caffeine.bedtimeText(now: Date())
    }

    private var learning: some View {
        HeraCard {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "moon.stars.fill", tint: ScoreKind.sleep.ink, size: 36)
                Text(tr("After your first nights I tell you when to turn off the light. Wear a watch or a ring, or enter the nights yourself.",
                        "Nach deinen ersten Nächten sage ich dir, wann das Licht ausgehen soll. Trag dafür Uhr oder Ring, oder trag die Nächte selbst ein."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
