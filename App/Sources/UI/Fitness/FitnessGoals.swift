import SwiftUI
import HeraCore

/// Own goals with the way that is already done.
struct FitnessGoalsSection: View {
    @Environment(AppModel.self) private var app
    @State private var showsFinished = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Goals", "Ziele"), actionTitle: tr("New goal", "Neues Ziel")) { app.open(.goal(key: nil)) }
            if open.isEmpty { empty } else { list(open) }
            if !finished.isEmpty { finishedPart }
        }
        .animation(.snappy, value: app.store.goals)
    }

    private var open: [StoredPlan<GoalPlan>] { app.store.goals.filter { !$0.isFinished } }
    private var finished: [StoredPlan<GoalPlan>] { app.store.goals.filter(\.isFinished) }

    private func list(_ goals: [StoredPlan<GoalPlan>]) -> some View {
        RowCard {
            VStack(spacing: 0) {
                ForEach(goals) { goal in
                    if goal.id != goals.first?.id { Hairline().padding(.leading, 44) }
                    FitnessGoalRow(goal: goal)
                }
                if goals.contains(where: { !$0.isFinished && $0.content.by != nil }) {
                    Text(tr("The small line in the bar shows how much of the time is over.", "Der kleine Strich im Balken zeigt, wie viel der Zeit vorbei ist."))
                        .font(.caption).foregroundStyle(Palette.label)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 44).padding(.bottom, 4)
                        // VoiceOver doesn't read the bar.
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var empty: some View {
        HeraCard {
            EmptyHint(symbol: "target", title: tr("What would you like to change?", "Was möchtest du ändern?"),
                      message: tr("Pick a number, a value and a day. Hera shows you how far you are.", "Wähl eine Zahl, einen Wert und einen Tag. Hera zeigt dir, wie weit du bist."),
                      actionTitle: tr("Set a goal", "Ziel setzen")) { app.open(.goal(key: nil)) }
        }
    }

    @ViewBuilder private var finishedPart: some View {
        Button { withAnimation(.snappy) { showsFinished.toggle() } } label: {
            HStack(spacing: 6) {
                Text(tr("Finished goals", "Abgeschlossene Ziele") + " (\(finished.count))")
                Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(showsFinished ? 180 : 0))
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Palette.label)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        if showsFinished { list(finished) }
    }
}

/// One goal: name, bar and a plain sentence about the distance. Opens the editor.
struct FitnessGoalRow: View {
    let goal: StoredPlan<GoalPlan>

    @Environment(AppModel.self) private var app

    var body: some View {
        let now = standing
        Button { app.open(.goal(key: goal.key)) } label: {
            HStack(alignment: .top, spacing: Space.medium) {
                SymbolBadge(symbol: goal.isFinished ? "checkmark" : goal.content.metric.symbol, tint: goal.content.metric.tint)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                        Spacer(minLength: Space.small)
                        if let now { share(now) }
                    }
                    if let now {
                        // The mark is taller than the bar.
                        FitnessGoalBar(share: now.share, timeShare: now.timeShare, isReached: now.isReached, colors: goal.content.metric.gradient).padding(.vertical, 3)
                    }
                    line(now)
                        .accessibilityLabel(sentence(now))
                        .font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(goal.isFinished ? tr("Open again", "Wieder öffnen") : tr("Finish", "Abschließen"), systemImage: goal.isFinished ? "arrow.uturn.backward" : "checkmark") {
                app.store.setFinished(!goal.isFinished, plan: goal.id)
            }
            Button(tr("Show history", "Verlauf zeigen"), systemImage: "chart.xyaxis.line") { app.open(.metric(goal.content.metric)) }
            Button(tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) { app.store.deletePlan(goal.id) }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String { goal.content.title.isEmpty ? goal.content.metric.title : goal.content.title }

    private var standing: GoalProgress? {
        let today = DayKey(Date())
        return GoalHelp.progress(goal.content, app.health[goal.content.metric], began: goal.startDay ?? today, today: today)
    }

    /// "7,200 · ◎ ≥ 8,000 · 12 d". The percentage already stands next to the name.
    private func line(_ progress: GoalProgress?) -> Text {
        if let progress, progress.isReached { return Text(unbroken(progress.text)) }
        let metric = goal.content.metric, now = progress.map { metric.text($0.current) } ?? "–"
        let left = timeLeft(progress).map { " · " + $0 } ?? ""
        return Text("\(unbroken(now)) · \(StatSign.target.inline)\u{00A0}\(unbroken(goal.content.goal.shortText(metric)))\(left)")
    }

    private func timeLeft(_ progress: GoalProgress?) -> String? {
        guard !goal.isFinished, let days = progress?.daysLeft else { return nil }
        if days > 0 { return tr("\(days)\u{00A0}d", "\(days)\u{00A0}T") }
        return goal.content.by == DayKey(Date()) ? tr("today", "heute") : tr("over", "vorbei")
    }

    /// The same for VoiceOver.
    private func sentence(_ progress: GoalProgress?) -> String {
        let metric = goal.content.metric, wanted = goal.content.goal.text(metric)
        guard let progress else { return unbroken(tr("No value yet, goal \(wanted)", "Noch kein Wert, Ziel \(wanted)")) }
        guard !progress.isReached else { return unbroken(progress.text) }
        let now = metric.text(progress.current)
        var text = tr("Now \(now), goal \(wanted).", "Jetzt \(now), Ziel \(wanted).")
        if !goal.isFinished, let days = progress.daysLeft {
            switch days {
            case 0: text += " " + (goal.content.by == DayKey(Date()) ? tr("Today is the last day.", "Heute ist der letzte Tag.") : tr("The date has passed.", "Das Datum ist vorbei."))
            case 1: text += " " + tr("1\u{00A0}day left.", "Noch 1\u{00A0}Tag.")
            default: text += " " + tr("\(days)\u{00A0}days left.", "Noch \(days)\u{00A0}Tage.")
            }
        }
        return unbroken(text)
    }

    /// Keeps "ml/kg/min" on one line.
    private func unbroken(_ text: String) -> String { text.replacingOccurrences(of: "/", with: "/\u{2060}") }

    private func share(_ progress: GoalProgress) -> some View {
        HStack(spacing: 3) {
            if progress.isReached { Image(systemName: "checkmark.circle.fill").imageScale(.small) }
            Text(progress.isReached ? tr("Reached", "Erreicht") : MetricID.strain.text(progress.share * 100)).monospacedDigit()
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(progress.isReached ? Palette.better : Palette.text)
    }
}

/// The way from the start to the goal. The small mark shows how much of the time is over.
struct FitnessGoalBar: View {
    let share: Double
    var timeShare: Double?
    var isReached = false
    let colors: [Color]

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Capsule().fill(fill).frame(width: max(8, width * CGFloat(share)))
                if let timeShare, !isReached {
                    Capsule().fill(Palette.text).frame(width: 2.5, height: 14).offset(x: max(0, min(width - 2.5, width * CGFloat(timeShare))))
                }
            }
        }
        .frame(height: 8)
        .animation(.snappy, value: share)
        .accessibilityHidden(true)
    }

    private var fill: AnyShapeStyle {
        isReached ? AnyShapeStyle(Palette.better) : AnyShapeStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
    }
}
