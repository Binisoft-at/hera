import SwiftUI
import WatchKit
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
            ScrollView {
                VStack(spacing: 8) {
                    BuddyFigure(mood: .idle, size: 64 * WatchSize.scale)
                    Text(tr("Open Hera on your iPhone once", "Öffne Hera einmal am iPhone")).font(.headline)
                    Text(tr("Your scores then appear here by themselves.", "Danach erscheinen deine Werte hier von selbst."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal)
            }
        }
    }
}

/// Pictures shrink with the watch, so that the smallest one shows the same page without scrolling. Text keeps the size the person chose.
enum WatchSize {
    /// 1 on a watch of 46 mm and more, 0.78 on the smallest.
    @MainActor static let scale: CGFloat = min(1, WKInterfaceDevice.current().screenBounds.width / 208)
}

extension View {
    /// A small title next to the clock. A large one would take a fifth of the screen from every page.
    func watchTitle(_ title: String) -> some View { navigationTitle(title).navigationBarTitleDisplayMode(.inline) }
    /// The dots for the pages sit on the right edge.
    func besidePageDots() -> some View { padding(.leading, 4).padding(.trailing, 12) }
}

/// Recovery large with its word, strain and sleep below: the answer to "how am I today?" in one look.
private struct ScoresPage: View {
    @Environment(WatchModel.self) private var model
    let snapshot: HeraSnapshot

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                NavigationLink(value: ScoreKind.recovery) { recovery }.buttonStyle(.plain)
                HStack(spacing: 0) {
                    small(.strain)
                    small(.sleep)
                }
                if model.isCurrent {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.headline).font(.headline)
                        if !snapshot.insight.isEmpty { Text(snapshot.insight).font(.footnote).foregroundStyle(.secondary) }
                    }
                } else {
                    Text(tr("Last update: \(HeraFormat.day(snapshot.day))", "Letzter Stand: \(HeraFormat.day(snapshot.day))"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .besidePageDots()
        }
        .watchTitle(tr("Today", "Heute"))
        .navigationDestination(for: ScoreKind.self) { ScorePage(snapshot: snapshot, kind: $0) }
    }

    private var recovery: some View {
        HStack(spacing: 10) {
            ScoreRing(score: snapshot.result(.recovery), size: 88 * WatchSize.scale, lineWidth: 10 * WatchSize.scale)
            VStack(alignment: .leading, spacing: 0) {
                // The ring says the name to VoiceOver already.
                Text(ScoreKind.recovery.title).font(.footnote.weight(.medium)).foregroundStyle(ScoreKind.recovery.ink).accessibilityHidden(true)
                if model.isCurrent, let score = snapshot.score(.recovery) {
                    if !score.word.isEmpty { Text(score.word).font(.title3.weight(.semibold)) }
                    if let note = score.result.state.note { Text(note).font(.caption2).foregroundStyle(.secondary) }
                }
            }
            .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private func small(_ kind: ScoreKind) -> some View {
        NavigationLink(value: kind) {
            VStack(spacing: 3) {
                ScoreRing(score: snapshot.result(kind), size: 56 * WatchSize.scale, lineWidth: 7 * WatchSize.scale,
                          target: kind == .strain && model.isCurrent ? snapshot.strainTarget : nil)
                Text(kind.title).font(.caption2).foregroundStyle(kind.ink).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// One score with its reasons, opened by a tap on its ring.
struct ScorePage: View {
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
                if let target {
                    let range = "\(HeraFormat.number(target.lowerBound))–\(kind.metric.text(target.upperBound))"
                    Text(tr("Today's target: \(range)", "Ziel heute: \(range)")).font(.footnote).foregroundStyle(kind.ink)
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .besidePageDots()
        }
        .watchTitle(kind.title)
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
        .watchTitle("Journal")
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
                choice(tr("No", "Nein"), 0)
                choice(tr("Yes", "Ja"), 1)
            }
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: question.answer)
    }

    /// The check mark belongs to the answer that was given, whichever it is.
    private func choice(_ title: String, _ value: Double) -> some View {
        let isChosen = question.answer == value
        return Button { model.answer(question, isChosen ? nil : value) } label: {
            HStack(spacing: 4) {
                if isChosen { Image(systemName: "checkmark").accessibilityHidden(true) }
                Text(title)
            }
            .font(.footnote.weight(isChosen ? .semibold : .regular))
            .frame(maxWidth: .infinity)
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
                VStack(spacing: 0) {
                    Text(question.answer.map { HeraFormat.number($0, decimals: decimals) } ?? "–").font(.headline.monospacedDigit())
                        .accessibilityLabel(question.answer.map { HeraFormat.number($0, decimals: decimals) } ?? tr("Not answered", "Nicht beantwortet"))
                    if !question.unit.isEmpty { Text(question.unit).font(.caption2).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                Button { model.answer(question, question.stepped(up: true)) } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("More", "Mehr"))
            }
            .buttonStyle(.bordered)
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
        .watchTitle(tr("Plan", "Plan"))
    }

    private func row(_ item: HeraSnapshot.PlanItem) -> some View {
        Button { model.toggle(item) } label: {
            HStack {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(item.isDone ? Palette.better : Palette.label)
                VStack(alignment: .leading) {
                    Text(item.title).font(.footnote.weight(.medium)).strikethrough(item.isDone)
                    // Something for "after the workout" has no time yet.
                    if !detail(item).isEmpty { Text(detail(item)).font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
        .sensoryFeedback(.success, trigger: item.isDone) { _, new in new }
    }

    private func detail(_ item: HeraSnapshot.PlanItem) -> String {
        [item.time.map { ClockTime($0).text }, item.minutes.map { HeraFormat.duration(minutes: $0) }].compactMap { $0 }.joined(separator: " · ")
    }
}
