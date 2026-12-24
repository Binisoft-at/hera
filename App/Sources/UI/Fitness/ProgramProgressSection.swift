import SwiftUI
import HeraCore

/// How it has been going: one bar per week, an honest sentence, and the targets of this week.
struct ProgramProgressSection: View {
    let progress: ProgramProgress

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Progress", "Fortschritt"), detail: total?.short, spokenDetail: total?.spoken)
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    ProgramWeekBars(weeks: progress.weeks, weekCount: progress.program.weekCount)
                    Text(progress.comment).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                    if let week = progress.weeks.last, !week.targets.isEmpty { targets(week) }
                }
            }
        }
    }

    private var total: (short: String, spoken: String)? {
        let done = progress.total.done, planned = progress.total.planned
        guard planned > 0 else { return nil }
        return (HeraFormat.count(done, of: planned), tr("\(done) of \(planned) done so far", "Bisher \(done) von \(planned) erledigt"))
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

/// How much of each week was done. A short program has a line per week with its numbers, a long one a column per week; a tap on
/// one shows its numbers.
private struct ProgramWeekBars: View {
    let weeks: [ProgramWeekProgress]
    let weekCount: Int?

    @State private var chosen: Int?
    @ScaledMetric(relativeTo: .subheadline) private var nameWidth: CGFloat = 66
    @ScaledMetric(relativeTo: .footnote) private var amountWidth: CGFloat = 70
    @Environment(\.dynamicTypeSize) private var typeSize

    private var count: Int { max(weekCount ?? weeks.count, weeks.count, 1) }

    var body: some View {
        // Two or four thin columns would leave most of the card empty.
        if count <= 4 { lines } else { columns }
    }

    // MARK: Lines

    private var lines: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            ForEach(1...count, id: \.self) { number in line(number) }
            ForEach(weeks.filter { $0.adherence.partly + $0.adherence.leftOut > 0 }) { week in words(week) }
        }
    }

    private func line(_ number: Int) -> some View {
        let week = weeks.first { $0.number == number }
        let share = week?.adherence.share ?? 0
        // With very large text the two names would leave no room for the bar.
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: Space.small))
        return layout {
            Text(tr("Week \(number)", "Woche \(number)"))
                .font(.subheadline)
                .foregroundStyle(week == nil ? Palette.label : Palette.text)
                .frame(width: isStacked ? nil : nameWidth, alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(week == nil ? Palette.track.opacity(0.35) : Palette.track)
                    if share > 0 { Capsule().fill(ScoreKind.recovery.barGradient).frame(width: max(10, proxy.size.width * CGFloat(share))) }
                }
            }
            .frame(height: 10)
            Text(amount(week))
                .font(.footnote)
                .foregroundStyle(week == nil ? Palette.label : Palette.body)
                .monospacedDigit()
                .frame(width: isStacked ? nil : amountWidth, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Week \(number)", "Woche \(number)"))
        .accessibilityValue(week?.text ?? tr("Not yet", "Noch nicht"))
    }

    private func amount(_ week: ProgramWeekProgress?) -> String {
        guard let week else { return tr("to come", "kommt noch") }
        guard week.adherence.planned > 0 else { return "–" }
        return "\(week.adherence.done)/\(week.adherence.planned)"
    }

    private func words(_ week: ProgramWeekProgress) -> some View {
        Text(tr("Week \(week.number): \(week.text)", "Woche \(week.number): \(week.text)")).font(.footnote).foregroundStyle(Palette.label).contentTransition(.opacity)
    }

    // MARK: Columns

    private var columns: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            ScrollView(.horizontal) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(1...count, id: \.self) { number in column(number) }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // The current weeks are what counts, also in a long program.
            .defaultScrollAnchor(weeks.count > 6 ? .trailing : .leading)
            if let week = weeks.first(where: { $0.number == (chosen ?? weeks.last?.number) }) {
                words(week)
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
            .frame(minWidth: 44, minHeight: 44)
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
            RowCard {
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
            SymbolBadge(symbol: symbol(item), tint: Palette.info)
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
