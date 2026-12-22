import SwiftUI
import HeraCore

struct WatchRoot: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if let snapshot = model.snapshot {
            TabView(selection: $model.page) {
                NavigationStack { ScoresPage(snapshot: snapshot) }.tag(WatchPage.scores)
                NavigationStack { EnergyPage(snapshot: snapshot) }.tag(WatchPage.energy)
                NavigationStack { JournalPage(snapshot: snapshot) }.tag(WatchPage.journal)
                if !snapshot.plan.isEmpty { NavigationStack { PlanPage(snapshot: snapshot) }.tag(WatchPage.plan) }
                NavigationStack { BreathePage() }.tag(WatchPage.breathe)
            }
            .tabViewStyle(.verticalPage)
            .onOpenURL { url in
                if let page = url.host().flatMap({ WatchPage(rawValue: $0) }) { model.page = page }
            }
        } else {
            VStack(spacing: 8) {
                BuddyFace(mood: .idle, size: 64)
                Text(tr("Open Hera on your iPhone once", "Öffne Hera einmal am iPhone")).font(.headline).multilineTextAlignment(.center)
                Text(tr("Your scores then appear here by themselves.", "Danach erscheinen deine Werte hier von selbst."))
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding()
        }
    }
}

/// Recovery large, strain and sleep beside it: the answer to "how am I today?" in one look.
private struct ScoresPage: View {
    @Environment(WatchModel.self) private var model
    let snapshot: HeraSnapshot

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                NavigationLink(value: ScoreKind.recovery) {
                    ScoreRing(score: snapshot.result(.recovery), size: 96, lineWidth: 11)
                }
                .buttonStyle(.plain)
                HStack(spacing: 18) {
                    small(.strain)
                    small(.sleep)
                }
                if model.isCurrent {
                    Text(snapshot.headline).font(.headline).multilineTextAlignment(.center)
                    if !snapshot.insight.isEmpty {
                        Text(snapshot.insight).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                } else {
                    Text(tr("Last update: \(HeraFormat.day(snapshot.day))", "Letzter Stand: \(HeraFormat.day(snapshot.day))"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(tr("Today", "Heute"))
        .navigationDestination(for: ScoreKind.self) { ScorePage(snapshot: snapshot, kind: $0) }
    }

    private func small(_ kind: ScoreKind) -> some View {
        NavigationLink(value: kind) {
            VStack(spacing: 3) {
                ScoreRing(score: snapshot.result(kind), size: 58, lineWidth: 7, target: kind == .strain && model.isCurrent ? snapshot.strainTarget : nil)
                Text(kind.title).font(.caption2).foregroundStyle(kind.ink)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct ScorePage: View {
    @Environment(WatchModel.self) private var model
    let snapshot: HeraSnapshot
    let kind: ScoreKind

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    ScoreRing(score: snapshot.result(kind), size: 70, lineWidth: 8, target: target)
                    VStack(alignment: .leading) {
                        if let word = score?.word { Text(word).font(.headline) }
                        if let note = snapshot.result(kind).state.note { Text(note).font(.caption2).foregroundStyle(.secondary) }
                    }
                }
                ForEach(score?.reasons ?? []) { reason in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(reason.title).font(.footnote.weight(.medium))
                            Text(reason.detail).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(HeraFormat.signed(reason.effect)).font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(color(reason.effect))
                    }
                    .accessibilityElement(children: .combine)
                }
                if let target {
                    Text(tr("Good for today: \(Int(target.lowerBound))–\(Int(target.upperBound)) %", "Gut für heute: \(Int(target.lowerBound))–\(Int(target.upperBound)) %"))
                        .font(.footnote).foregroundStyle(kind.ink)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(kind.title)
    }

    /// More points are good news for every score but stress. For strain they only add up.
    private func color(_ effect: Double) -> Color {
        if kind == .strain { return Palette.text }
        return abs(effect) < 0.5 ? Palette.label : (effect > 0) == (kind != .stress) ? Palette.better : Palette.worse
    }

    /// Yesterday's word, reasons and target would look like today's.
    private var score: HeraSnapshot.Score? { model.isCurrent ? snapshot.score(kind) : nil }
    private var target: ClosedRange<Double>? { kind == .strain && model.isCurrent ? snapshot.strainTarget : nil }
}

private struct EnergyPage: View {
    let snapshot: HeraSnapshot

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ScoreKind.energy.metric.text(snapshot.energyNow(at: timeline.date))).font(.title2.weight(.semibold).monospacedDigit())
                        Text(tr("left", "übrig")).font(.footnote).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    curve(at: timeline.date).frame(height: 60)
                    HStack {
                        ScoreRing(score: snapshot.result(.stress, at: timeline.date), size: 44, lineWidth: 5)
                        VStack(alignment: .leading) {
                            Text(ScoreKind.stress.title).font(.footnote.weight(.medium)).foregroundStyle(ScoreKind.stress.ink)
                            Text(snapshot.isCurrent(at: timeline.date) ? snapshot.score(.stress)?.word ?? "" : "").font(.footnote)
                        }
                    }
                    if let bedtime = snapshot.bedtime, snapshot.isCurrent(at: timeline.date) {
                        Label(tr("In bed by \(ClockTime(bedtime).text)", "Im Bett um \(ClockTime(bedtime).text)"), systemImage: ScoreKind.sleep.symbol)
                            .font(.footnote).foregroundStyle(ScoreKind.sleep.ink)
                    }
                }
                // The page dots sit on the right edge.
                .padding(.leading, 4)
                .padding(.trailing, 14)
            }
        }
        .navigationTitle(tr("Energy", "Energie"))
    }

    private func curve(at now: Date) -> some View {
        Canvas { context, size in
            let points = snapshot.energy
            guard let first = points.first?.date, let last = points.last?.date, last > first else { return }
            func place(_ date: Date, _ value: Double) -> CGPoint {
                CGPoint(x: size.width * date.timeIntervalSince(first) / last.timeIntervalSince(first), y: 3 + (size.height - 6) * (1 - value / 100))
            }
            for isForecast in [false, true] {
                var path = Path()
                // The dashed part starts where the measured one ends.
                let part = points.enumerated().filter { $0.element.isForecast == isForecast || (isForecast && $0.offset + 1 < points.count && points[$0.offset + 1].isForecast) }
                for (index, point) in part.map(\.element).enumerated() {
                    if index == 0 { path.move(to: place(point.date, point.value)) } else { path.addLine(to: place(point.date, point.value)) }
                }
                context.stroke(path, with: .color(ScoreKind.energy.gradient[1].opacity(isForecast ? 0.6 : 1)),
                               style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: isForecast ? [2, 5] : []))
            }
            if let value = snapshot.energyNow(at: now) {
                let middle = place(min(max(now, first), last), value)
                context.fill(Path(ellipseIn: CGRect(x: middle.x - 4, y: middle.y - 4, width: 8, height: 8)), with: .color(.white))
            }
        }
        .accessibilityLabel(tr("Energy through the day", "Energie über den Tag"))
    }
}

/// Yes or no with one tap, amounts step by step.
private struct JournalPage: View {
    @Environment(WatchModel.self) private var model
    let snapshot: HeraSnapshot

    var body: some View {
        List {
            if snapshot.questions.isEmpty {
                Text(tr("Pick favourites in the journal on your iPhone. They then appear here.",
                        "Wähle im Journal am iPhone deine Favoriten. Dann erscheinen sie hier."))
                    .font(.footnote).foregroundStyle(.secondary)
            } else if day < model.today {
                // After midnight, and in the morning before the iPhone has sent anything.
                Text(about).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(snapshot.questions) { question in
                if question.step == nil { YesNoRow(question: question) } else { AmountRow(question: question) }
            }
        }
        .navigationTitle("Journal")
    }

    private var day: DayKey { snapshot.questionsDay ?? snapshot.day }
    private var about: String {
        model.today - day < 7 ? tr("About \(HeraFormat.weekday(day.weekday)) evening", "Zum \(HeraFormat.weekday(day.weekday))abend")
            : tr("About \(HeraFormat.day(day))", "Zum \(HeraFormat.day(day))")
    }
}

private struct YesNoRow: View {
    @Environment(WatchModel.self) private var model
    let question: HeraSnapshot.Question

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(question.title, systemImage: question.symbol).font(.footnote.weight(.medium))
            HStack {
                choice(tr("No", "Nein"), 0, "xmark")
                choice(tr("Yes", "Ja"), 1, "checkmark")
            }
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: question.answer)
    }

    private func choice(_ title: String, _ value: Double, _ symbol: String) -> some View {
        let isChosen = question.answer == value
        return Button { model.answer(question, isChosen ? nil : value) } label: {
            Label(title, systemImage: symbol).font(.footnote).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(isChosen ? Palette.accent : .gray)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct AmountRow: View {
    @Environment(WatchModel.self) private var model
    let question: HeraSnapshot.Question
    private var decimals: Int { (question.step ?? 1) < 1 ? 1 : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(question.title, systemImage: question.symbol).font(.footnote.weight(.medium))
            HStack {
                Button { model.answer(question, question.stepped(up: false)) } label: { Image(systemName: "minus") }
                    .disabled((question.answer ?? 0) <= 0 && question.answer != nil)
                    .accessibilityLabel(tr("Less", "Weniger"))
                Text(question.answer.map { HeraFormat.number($0, decimals: decimals) } ?? "–")
                    .font(.headline.monospacedDigit()).frame(maxWidth: .infinity)
                Button { model.answer(question, question.stepped(up: true)) } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("More", "Mehr"))
            }
            .buttonStyle(.bordered)
            if !question.unit.isEmpty { Text(question.unit).font(.caption2).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: question.answer)
    }
}

private struct PlanPage: View {
    @Environment(WatchModel.self) private var model
    let snapshot: HeraSnapshot

    var body: some View {
        List {
            if !model.isCurrent {
                Text(tr("Plan for \(HeraFormat.day(snapshot.day))", "Plan vom \(HeraFormat.day(snapshot.day))")).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(snapshot.plan) { item in row(item) }
        }
        .navigationTitle(tr("Plan", "Plan"))
    }

    private func row(_ item: HeraSnapshot.PlanItem) -> some View {
        Button { model.toggle(item) } label: {
            HStack {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(item.isDone ? Palette.better : Palette.label)
                VStack(alignment: .leading) {
                    Text(item.title).font(.footnote.weight(.medium)).strikethrough(item.isDone)
                    Text(detail(item)).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .sensoryFeedback(.success, trigger: item.isDone) { _, new in new }
    }

    private func detail(_ item: HeraSnapshot.PlanItem) -> String {
        [item.time.map { ClockTime($0).text }, item.minutes.map { HeraFormat.duration(minutes: $0) }].compactMap { $0 }.joined(separator: " · ")
    }
}
