import SwiftUI
import WatchKit
import HeraCore

struct WatchRoot: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if model.showsDemoNight {
            NavigationStack { NightPage() }
        } else if model.showsDemoFaces {
            DemoFaces(snapshot: model.snapshot)
        } else if let snapshot = model.snapshot {
            TabView(selection: $model.page) {
                NavigationStack { ScoresPage(snapshot: snapshot) }.tag(WatchPage.scores)
                NavigationStack { EnergyPage(snapshot: snapshot) }.tag(WatchPage.energy)
                if let health = snapshot.health, health.value != nil { NavigationStack { HealthPage(health: health) }.tag(WatchPage.health) }
                NavigationStack { JournalPage(snapshot: snapshot) }.tag(WatchPage.journal)
                if !snapshot.plan.isEmpty { NavigationStack { PlanPage(snapshot: snapshot) }.tag(WatchPage.plan) }
                NavigationStack { BreathePage() }.tag(WatchPage.breathe)
            }
            .tabViewStyle(.verticalPage)
            .onOpenURL { url in
                guard let page = url.host().flatMap({ WatchPage(rawValue: $0) }) else { return }
                // A face can be ahead of the pages, and a page that isn't there would leave an empty screen.
                model.page = page == .health && snapshot.health?.value == nil ? .scores : page
            }
        } else {
            WatchHint(mood: .idle, title: tr("Open Hera on your iPhone once", "Öffne Hera einmal am iPhone"),
                      text: tr("Your scores then appear here by themselves.", "Danach erscheinen deine Werte hier von selbst."))
        }
    }
}

/// A page with nothing else on it. Only there, and at the end of a breathing exercise, Hera is on the watch.
struct WatchHint: View {
    let mood: BuddyMood
    let title: String
    let text: String

    var body: some View {
        ScrollView {
            VStack(spacing: Space.small) {
                BuddyFigure(mood: mood, size: 64 * WatchSize.scale)
                Text(title).font(.headline).foregroundStyle(Palette.text)
                Text(text).font(.footnote).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Space.small)
        }
    }
}

/// Under numbers of an earlier day.
struct WaitingNote: View {
    /// With Apple Health on the watch nobody has to wait for the iPhone.
    private var text: String {
        NightWatch.shared.access == .asked ? tr("Today's numbers come by themselves after you wake up.", "Die Werte von heute kommen nach dem Aufwachen von selbst.")
            : tr("Today's numbers come as soon as your iPhone sends them.", "Die Werte von heute kommen, sobald dein iPhone sie schickt.")
    }

    var body: some View {
        Text(text)
            .font(.footnote).foregroundStyle(Palette.label)
    }
}

/// Under the word of a score: "≈ for now", "so far", "3/7 nights". Nothing when the number is final.
private struct StateNote: View {
    let state: ScoreState
    let isAbout: Bool

    var body: some View {
        if let note = isAbout ? AboutText.note : state.note {
            Text(note).font(.caption2).foregroundStyle(Palette.label)
                // Beside a ring "Kein Schlaf aufgezeichnet" has two lines, and its long word is wider than one. Smaller is better than broken.
                .lineLimit(isAbout ? 1 : 2).minimumScaleFactor(0.6)
                .accessibilityLabel(isAbout ? tr("For now", "Vorläufig") : state.spokenNote ?? note)
        }
    }
}

/// From when the numbers are. Nothing while they are from today. It stands beside a ring, where "Stand: Donnerstag," has no room: so the day
/// and the time have lines of their own, and a long one gets smaller instead of breaking inside the word.
struct AgeNote: View {
    let snapshot: HeraSnapshot

    var body: some View {
        if let age = snapshot.age(at: Date()) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach([tr("As of", "Stand:")] + age.components(separatedBy: ", "), id: \.self) { line in Text(line) }
            }
            .font(.footnote.weight(.medium)).foregroundStyle(Palette.text)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(FaceText.asOf(age))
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
    func besidePageDots() -> some View { padding(.leading, 4).padding(.trailing, Space.medium) }
    /// Numbers of an earlier day are paler than today's, as in the widgets.
    func paler(_ isOlder: Bool) -> some View { opacity(isOlder ? 0.6 : 1) }
}

/// Recovery large with its word, strain and sleep below: the answer to "how am I today?" in one look.
private struct ScoresPage: View {
    @Environment(WatchModel.self) private var model
    let snapshot: HeraSnapshot

    var body: some View {
        // The "≈" goes by itself when the night counts as over.
        TimelineView(.everyMinute) { timeline in page(at: timeline.date) }
            .watchTitle(tr("Today", "Heute"))
            .navigationDestination(for: ScoreKind.self) { ScorePage(snapshot: snapshot, kind: $0) }
    }

    private func page(at date: Date) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.small) {
                // First, because the watch can only be early once this was answered. Gone afterwards.
                NightRow()
                NavigationLink(value: ScoreKind.recovery) { recovery(at: date) }.buttonStyle(.plain)
                HStack(spacing: 0) {
                    small(.strain, at: date)
                    small(.sleep, at: date)
                }
                if model.isCurrent {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.headline).font(.headline).foregroundStyle(Palette.text)
                        if !snapshot.insight.isEmpty { Text(snapshot.insight.keepingRanges).font(.footnote).foregroundStyle(Palette.body) }
                    }
                } else {
                    WaitingNote()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .besidePageDots()
        }
    }

    private func recovery(at date: Date) -> some View {
        let isAbout = snapshot.isAbout(.recovery, at: date)
        return HStack(spacing: Space.medium) {
            ScoreRing(score: snapshot.lastResult(.recovery, at: date), size: 88 * WatchSize.scale, lineWidth: 10 * WatchSize.scale, isAbout: isAbout).paler(!model.isCurrent)
            VStack(alignment: .leading, spacing: 0) {
                // The ring says the name to VoiceOver already.
                Text(ScoreKind.recovery.title).font(.footnote.weight(.medium)).foregroundStyle(ScoreKind.recovery.ink).accessibilityHidden(true)
                if model.isCurrent, let score = snapshot.score(.recovery) {
                    if !score.word.isEmpty { Text(score.word).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1) }
                    StateNote(state: score.result.state, isAbout: isAbout)
                } else if !model.isCurrent {
                    // Where today's word stands. A line above the rings would push the names of the small ones off the screen.
                    AgeNote(snapshot: snapshot)
                }
            }
            .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private func small(_ kind: ScoreKind, at date: Date) -> some View {
        NavigationLink(value: kind) {
            VStack(spacing: 3) {
                ScoreRing(score: snapshot.lastResult(kind, at: date), size: 56 * WatchSize.scale, lineWidth: 7 * WatchSize.scale,
                          target: kind == .strain && model.isCurrent ? snapshot.strainTarget : nil, isAbout: snapshot.isAbout(kind, at: date))
                    .paler(!model.isCurrent)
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
        TimelineView(.everyMinute) { timeline in page(isAbout: snapshot.isAbout(kind, at: timeline.date)) }
            .watchTitle(kind.title)
    }

    private func page(isAbout: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    ScoreRing(score: result, size: 72 * WatchSize.scale, lineWidth: 8 * WatchSize.scale, target: target, isAbout: isAbout).paler(!model.isCurrent)
                    VStack(alignment: .leading, spacing: 2) {
                        if let word = score?.word, !word.isEmpty {
                            // "Ausgezeichnet" is wider than the place beside the ring.
                            Text(word).font(.headline).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.5)
                        }
                        if model.isCurrent {
                            StateNote(state: result.state, isAbout: isAbout)
                        } else if result.state.hasNumber {
                            AgeNote(snapshot: snapshot)
                        }
                    }
                }
                if !model.isCurrent { WaitingNote() }
                if let target {
                    let range = "\(HeraFormat.number(target.lowerBound))–\(kind.metric.text(target.upperBound))"
                    Text("\(StatSign.target.inline) \(range.keepingRanges)").font(.footnote.monospacedDigit()).foregroundStyle(kind.ink)
                        .accessibilityLabel(tr("Today's target: \(range)", "Ziel heute: \(range)"))
                }
                ForEach(score?.reasons ?? []) { reason in
                    HStack(spacing: Space.small) {
                        VStack(alignment: .leading) {
                            // One long word like "Handgelenktemperatur" gets smaller on a small watch, instead of breaking in the middle.
                            Text(reason.title).font(.footnote.weight(.medium)).foregroundStyle(Palette.text)
                                .lineLimit(reason.title.contains(" ") ? nil : 1).minimumScaleFactor(0.7)
                            // The parts of Strain only have the points that stand at the end of the row.
                            if kind != .strain { Text(reason.detail).font(.caption2).foregroundStyle(Palette.label) }
                        }
                        Spacer(minLength: 0)
                        Text(HeraFormat.signed(reason.effect)).font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(color(reason.effect))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .besidePageDots()
        }
    }

    /// More points are good news for every score but stress. For strain they only add up.
    private func color(_ effect: Double) -> Color {
        if kind == .strain { return Palette.text }
        return abs(effect) < 0.5 ? Palette.label : (effect > 0) == (kind != .stress) ? Palette.better : Palette.worse
    }

    /// Yesterday's word, reasons and target would look like today's.
    private var score: HeraSnapshot.Score? { model.isCurrent ? snapshot.score(kind) : nil }
    private var result: ScoreResult { snapshot.lastResult(kind, at: Date()) }
    private var target: ClosedRange<Double>? { kind == .strain && model.isCurrent ? snapshot.strainTarget : nil }
}

/// Yes or no with one tap, amounts step by step.
private struct JournalPage: View {
    @Environment(WatchModel.self) private var model
    let snapshot: HeraSnapshot

    var body: some View {
        Group {
            if snapshot.questions.isEmpty {
                WatchHint(mood: .explaining, title: tr("Your favourites go here", "Hier ist Platz für deine Favoriten"),
                          text: tr("Pick them in the journal on your iPhone.", "Wähle sie im Journal am iPhone."))
            } else {
                List {
                    // After midnight, and in the morning before the iPhone has sent anything.
                    if day < model.today { Text(about).font(.footnote).foregroundStyle(Palette.label).listRowBackground(Color.clear) }
                    ForEach(snapshot.questions) { question in
                        if question.step == nil { YesNoRow(question: question) } else { AmountRow(question: question) }
                    }
                    .listItemTint(Palette.card)
                }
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

/// What is asked. The symbol only helps to find it again, so it keeps back.
private struct QuestionTitle: View {
    let question: HeraSnapshot.Question

    var body: some View {
        Label { Text(question.title).foregroundStyle(Palette.text) } icon: { Image(systemName: question.symbol).foregroundStyle(Palette.label) }
            .font(.footnote.weight(.medium))
    }
}

private struct YesNoRow: View {
    @Environment(WatchModel.self) private var model
    let question: HeraSnapshot.Question

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            QuestionTitle(question: question)
            HStack(spacing: Space.small) {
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
            // On its own pale tint the colour of the tint would be hard to read.
            .foregroundStyle(Palette.text)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(isChosen ? Palette.accent : Palette.label)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct AmountRow: View {
    @Environment(WatchModel.self) private var model
    let question: HeraSnapshot.Question
    private var decimals: Int { (question.step ?? 1) < 1 ? 1 : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            QuestionTitle(question: question)
            HStack(spacing: Space.small) {
                Button { model.answer(question, question.stepped(up: false)) } label: { Image(systemName: "minus") }
                    .disabled((question.answer ?? 0) <= 0 && question.answer != nil)
                    .accessibilityLabel(tr("Less", "Weniger"))
                VStack(spacing: 0) {
                    Text(question.answer.map { HeraFormat.number($0, decimals: decimals) } ?? "–").font(.headline.monospacedDigit()).foregroundStyle(Palette.text)
                        .accessibilityLabel(question.answer.map { HeraFormat.number($0, decimals: decimals) } ?? tr("Not answered", "Nicht beantwortet"))
                    if !question.unit.isEmpty { Text(question.unit).font(.caption2).foregroundStyle(Palette.label) }
                }
                .lineLimit(1)
                // "Zigaretten" between the two buttons of a small watch.
                .minimumScaleFactor(0.5)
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
                Text(tr("Plan for \(HeraFormat.day(snapshot.day))", "Plan vom \(HeraFormat.day(snapshot.day))"))
                    .font(.footnote).foregroundStyle(Palette.label).listRowBackground(Color.clear)
            }
            ForEach(snapshot.plan) { item in row(item) }.listItemTint(Palette.card)
        }
        .watchTitle(tr("Plan", "Plan"))
    }

    private func row(_ item: HeraSnapshot.PlanItem) -> some View {
        Button { model.toggle(item) } label: {
            HStack(spacing: Space.small) {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.isDone ? Palette.better : Palette.accent).accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(item.title).font(.footnote.weight(.medium)).foregroundStyle(item.isDone ? Palette.label : Palette.text)
                    // Something for "after the workout" has no time yet.
                    if !detail(item).isEmpty { Text(detail(item)).font(.caption2).foregroundStyle(Palette.label) }
                }
            }
        }
        .accessibilityValue(item.isDone ? tr("Done", "Erledigt") : tr("Open", "Offen"))
        .sensoryFeedback(.success, trigger: item.isDone) { _, new in new }
    }

    private func detail(_ item: HeraSnapshot.PlanItem) -> String {
        [item.time.map { ClockTime($0).text }, item.minutes.map { HeraFormat.duration(minutes: $0) }].compactMap { $0 }.joined(separator: " · ")
    }
}
