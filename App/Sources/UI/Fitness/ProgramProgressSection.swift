import SwiftUI
import HeraCore

/// How it has been going: one bar per week, an honest sentence, and the targets of this week.
struct ProgramProgressSection: View {
    let progress: ProgramProgress

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Progress", "Fortschritt"), detail: totalText)
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    ProgramWeekBars(weeks: progress.weeks, weekCount: progress.program.weekCount)
                    Text(progress.comment).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                    if let week = progress.weeks.last, !week.targets.isEmpty { targets(week) }
                }
            }
        }
    }

    private var totalText: String? {
        guard progress.total.planned > 0 else { return nil }
        return tr("\(progress.total.done) of \(progress.total.planned) done so far", "Bisher \(progress.total.done) von \(progress.total.planned) erledigt")
    }

    private func targets(_ week: ProgramWeekProgress) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Hairline()
            Text(tr("Targets in week \(week.number)", "Ziele in Woche \(week.number)")).font(.footnote.weight(.medium)).foregroundStyle(Palette.label)
            ForEach(week.targets) { target in
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(target.text).foregroundStyle(Palette.body)
                        Text(word(target)).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: symbol(target.state)).foregroundStyle(target.state == .reached ? Palette.better : Palette.label).accessibilityHidden(true)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func symbol(_ state: TargetProgress.State) -> String {
        switch state {
        case .reached: "checkmark.circle.fill"
        case .notReached: "circle"
        case .open: "circle.dotted"
        case .unknown: "questionmark.circle"
        }
    }

    private func word(_ target: TargetProgress) -> String {
        // An average can still change until Sunday, but it is good to know that it fits so far.
        if target.state == .open, let value = target.value, target.target.goal.isMet(by: value) {
            return tr("Met so far, the week isn't over", "Bisher erreicht, die Woche läuft noch")
        }
        return switch target.state {
        case .reached: tr("Reached", "Erreicht")
        case .notReached: tr("Not reached", "Nicht erreicht")
        case .open: tr("The week isn't over", "Die Woche läuft noch")
        case .unknown: tr("Too few days with data", "Zu wenige Tage mit Daten")
        }
    }
}

/// One column per week, as high as the share that was done. Weeks to come are only a dot. Tap a column for the numbers.
private struct ProgramWeekBars: View {
    let weeks: [ProgramWeekProgress]
    let weekCount: Int?

    @State private var chosen: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            ScrollView(.horizontal) {
                HStack(alignment: .bottom, spacing: Space.small) {
                    ForEach(1...max(weekCount ?? weeks.count, weeks.count, 1), id: \.self) { number in column(number) }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // The current weeks are what counts, also in a long program.
            .defaultScrollAnchor(weeks.count > 6 ? .trailing : .leading)
            if let week = weeks.first(where: { $0.number == (chosen ?? weeks.last?.number) }) {
                Text(tr("Week \(week.number): \(week.text)", "Woche \(week.number): \(week.text)")).font(.footnote).foregroundStyle(Palette.label).contentTransition(.opacity)
            }
        }
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private func column(_ number: Int) -> some View {
        let week = weeks.first { $0.number == number }
        let share = week?.adherence.share ?? 0
        let isChosen = number == (chosen ?? weeks.last?.number)
        return Button { withAnimation(.snappy) { chosen = number } } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .bottom) {
                    Capsule().fill(week == nil ? Palette.track.opacity(0.35) : Palette.track)
                    if week != nil { Capsule().fill(ScoreKind.recovery.barGradient).frame(height: max(8, 72 * CGFloat(share))) }
                }
                .frame(width: 18, height: 72)
                Text(verbatim: "\(number)").font(.caption2.weight(isChosen ? .bold : .regular)).foregroundStyle(isChosen ? Palette.text : Palette.label)
            }
            .frame(minWidth: 30, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(week == nil)
        .accessibilityLabel(tr("Week \(number)", "Woche \(number)"))
        .accessibilityValue(week?.text ?? tr("Not yet", "Noch nicht"))
    }
}

/// What the rules changed so far, and why. Trust needs reasons.
struct ProgramChangesSection: View {
    let changes: [PlannedItem]

    @State private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Adjusted for you", "Für dich angepasst"), detail: changes.count == 1 ? tr("1 change so far", "Bisher 1 Änderung") : tr("\(changes.count) changes so far", "Bisher \(changes.count) Änderungen"))
            HeraCard(padding: Space.medium) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(showsAll ? changes : Array(changes.prefix(4))) { item in
                        if item.id != changes.first?.id { Hairline().padding(.leading, 44) }
                        row(item)
                    }
                    if changes.count > 4 {
                        Button(showsAll ? tr("Show fewer", "Weniger anzeigen") : tr("Show all", "Alle anzeigen")) { withAnimation(.snappy) { showsAll.toggle() } }
                            .font(.subheadline.weight(.medium))
                            .buttonStyle(.plain)
                            .foregroundStyle(Palette.accent)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                    }
                }
            }
        }
    }

    private func row(_ item: PlannedItem) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: symbol(item))
            VStack(alignment: .leading, spacing: 3) {
                Text(HeraFormat.relativeDay(item.day, today: DayKey(Date()))).font(.caption).foregroundStyle(Palette.label)
                if let reason = item.reason { Text(reason).font(.subheadline).foregroundStyle(Palette.text) }
                if let text = item.change?.text, !text.isEmpty { Text(text).font(.footnote).foregroundStyle(Palette.label) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func symbol(_ item: PlannedItem) -> String {
        switch item.change?.kind {
        case .insteadOf: "arrow.triangle.2.circlepath"
        case .shortened: "scissors"
        case .leftOut: "minus"
        case .movedTo, .movedFrom: "arrow.right"
        case .shifted: "clock"
        case .added: "plus"
        case nil: "sparkles"
        }
    }
}
