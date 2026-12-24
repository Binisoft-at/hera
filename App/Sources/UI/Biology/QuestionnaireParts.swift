import SwiftUI
import HeraCore

/// The first page: a welcome the first time, later the list of topics with what is open.
struct QuestionnaireStart: View {
    let states: [QuestionBlockState]
    let isFirstTime: Bool
    let open: (Int) -> Void
    let start: () -> Void

    /// All ticks take the same room, so titles and lines start at the same edge.
    @ScaledMetric(relativeTo: .title3) private var symbolWidth: CGFloat = 24

    private var isComplete: Bool { states.allSatisfy(\.isDone) }
    /// Nothing is open, but some answers are more than half a year old.
    private var isOnlyOld: Bool { !isComplete && states.allSatisfy { $0.answered == $0.total } }

    var body: some View {
        HeraPage(spacing: Space.large, topOnMac: Space.medium) {
            if isFirstTime { welcome } else { overview }
            topics
            Text(BioAgeResult.whatItIs).font(.footnote).foregroundStyle(Palette.label).padding(.horizontal, 4)
        }
        .safeAreaInset(edge: .bottom) { if isFirstTime || !isComplete { bar } }
    }

    private var bar: some View {
        Button(action: start) {
            Text(startTitle).font(.headline).foregroundStyle(Palette.onAccent).frame(maxWidth: .infinity, minHeight: 30)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(Palette.accent)
        .frame(maxWidth: 560)
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.small)
    }

    private var startTitle: String {
        if isFirstTime { return tr("Answer the questions", "Fragen beantworten") }
        return isOnlyOld ? tr("Check my answers", "Antworten prüfen") : tr("Answer open questions", "Offene Fragen beantworten")
    }

    private var welcome: some View {
        VStack(spacing: Space.large) {
            BuddyFigure(mood: .encouraging, size: 104)
            Text(tr("What your watch can't know", "Was deine Uhr nicht wissen kann"))
                .font(.title2.weight(.bold)).foregroundStyle(Palette.text).multilineTextAlignment(.center)
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    point("clock", tr("About four minutes", "Ungefähr vier Minuten"), tr("\(states.count) short topics, one after the other.", "\(states.count) kurze Themen, eines nach dem anderen."))
                    point("forward", tr("Skip whatever you like", "Überspring, was du willst"), tr("A missing answer never counts against you.", "Eine fehlende Antwort zählt nie gegen dich."))
                    point("lock.fill", tr("Stays on your devices", "Bleibt auf deinen Geräten"), tr("Not in iCloud. A Mac gets its copy directly from your iPhone.", "Nicht in der iCloud. Ein Mac bekommt seine Kopie direkt von deinem iPhone."))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.large)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: Palette.label)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                Text(text).font(.footnote).foregroundStyle(Palette.label)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var overview: some View {
        HeraCard { BuddyCard(title: overviewTitle, text: overviewText) }
    }

    private var overviewTitle: String {
        if isComplete { return tr("Everything is answered", "Alles ist beantwortet") }
        return isOnlyOld ? tr("Still true?", "Stimmt das noch?") : tr("A few questions are still open", "Ein paar Fragen sind noch offen")
    }

    private var overviewText: String {
        if isComplete { return tr("Tap a topic to change something.", "Tippe auf ein Thema, wenn sich etwas geändert hat.") }
        return isOnlyOld ? tr("Some answers are more than half a year old.", "Ein paar Antworten sind älter als ein halbes Jahr.")
            : tr("Your answers make the number surer. You can always skip.", "Deine Antworten machen die Zahl sicherer. Überspringen geht jederzeit.")
    }

    private var topics: some View {
        HeraCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(states.enumerated()), id: \.element.id) { index, state in
                    if index > 0 { Hairline().padding(.leading, Space.large + symbolWidth + Space.medium) }
                    Button { open(index) } label: { topic(state) }.buttonStyle(.plain)
                }
            }
            .padding(.vertical, Space.small)
        }
    }

    private func topic(_ state: QuestionBlockState) -> some View {
        // In line with the title: some answers need three or four lines.
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Image(systemName: symbol(state)).font(.title3).foregroundStyle(state.isDone ? Palette.better : state.due.isEmpty ? Palette.axis : Palette.info)
                .frame(width: symbolWidth)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.block.title.text).font(.body.weight(.medium)).foregroundStyle(Palette.text)
                if !isFirstTime, let summary = state.summary {
                    Text(summary).font(.footnote).foregroundStyle(Palette.label)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            ShortText(note(state), spoken: state.due.isEmpty && !state.isDone ? tr("\(state.answered) of \(state.total)", "\(state.answered) von \(state.total)") : note(state))
                .font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
        }
        .padding(.horizontal, Space.large)
        .padding(.vertical, Space.small)
        .frame(minHeight: 50)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func symbol(_ state: QuestionBlockState) -> String {
        if !state.due.isEmpty { return "arrow.clockwise.circle" }
        return state.isDone ? "checkmark.circle.fill" : "circle"
    }

    private func note(_ state: QuestionBlockState) -> String {
        if !state.due.isEmpty { return tr("Still true?", "Stimmt das noch?") }
        return state.isDone ? "" : "\(state.answered)/\(state.total)"
    }
}

/// The closing moment: Hera thinks while the number is calculated, then the number, her word that the answers are saved, and what would
/// make the number surer.
struct QuestionnaireResult: View {
    let done: () -> Void

    @Environment(AppModel.self) private var app
    /// A short pause, so the new number is the one from these answers.
    @State private var hasWaited = false

    private var isReady: Bool { hasWaited && app.health.phase == .ready && !app.health.isCalculating }

    private var hasAnswered: Bool { app.store.person.answers.hasOwnAnswers }

    /// Her joy is about the finished questions, never about the number. After the hardest answers she is simply there.
    private var mood: BuddyMood {
        if !hasAnswered { return .idle }
        return app.store.person.answers.needsKindWords ? .supportive : .celebrating
    }

    private var isUrgent: Bool { app.health.currentBioAge?.isUrgent == true }

    var body: some View {
        HeraPage(spacing: Space.large) {
            if isReady { answer } else { CalculatingNote().padding(.top, Space.section) }
        }
        .animation(.snappy, value: isReady)
        .safeAreaInset(edge: .bottom) { bar }
        .sensoryFeedback(.success, trigger: isReady) { _, new in new && mood == .celebrating && !isUrgent }
        .task {
            try? await Task.sleep(for: .seconds(1.4))
            hasWaited = true
        }
    }

    private var bar: some View {
        Button(action: done) {
            Text(tr("Done", "Fertig")).font(.headline).foregroundStyle(Palette.onAccent).frame(maxWidth: .infinity, minHeight: 30)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(Palette.accent)
        .frame(maxWidth: 560)
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.small)
    }

    @ViewBuilder private var answer: some View {
        if let result = app.health.currentBioAge {
            if result.isUrgent {
                UrgentPressureCard()
                NoteLine(symbol: "checkmark.circle", text: savedTitle + ".").padding(.horizontal, 4)
            } else if result.hasNumber {
                HeraCard {
                    VStack(spacing: Space.large) {
                        BioAgeHeadline(result: result)
                        Pill(text: BioTexts.confidence(result), symbol: "checkmark.seal.fill", tint: result.confidenceLevel.tint)
                    }
                    .frame(maxWidth: .infinity)
                }
                .transition(.opacity)
                Text(BioTexts.meaning).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
                saved(tr("You can change them whenever something is different.", "Du kannst sie ändern, wann immer sich etwas ändert."))
                if !result.gaps.isEmpty { surer(result) }
            } else {
                saved(nil)
                BioMissingCard(result: result).transition(.opacity)
            }
        } else {
            saved(tr("Your first number comes as soon as I know a few of your days and nights.", "Deine erste Zahl kommt, sobald ich ein paar deiner Tage und Nächte kenne."))
        }
    }

    private var savedTitle: String {
        hasAnswered ? tr("Your answers are saved", "Deine Antworten sind gesichert") : tr("You can answer the rest any time", "Den Rest kannst du jederzeit beantworten")
    }

    /// The one figure of this page.
    private func saved(_ text: String?) -> some View {
        HeraCard {
            BuddyCard(mood: mood, title: savedTitle,
                      text: hasAnswered ? text : tr("What you entered is saved. A missing answer never counts against you. You find the questions again in Biology.",
                                                    "Was du eingetragen hast, ist gesichert. Eine fehlende Antwort zählt nie gegen dich. Du findest die Fragen wieder unter Biologie."))
        }
        .transition(.opacity)
    }

    private func surer(_ result: BioAgeResult) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What makes the number surer", "Was die Zahl sicherer macht"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ForEach(result.gaps.prefix(3)) { gap in GapRow(gap: gap) }
                }
            }
        }
    }
}

/// Someone waits for the result of their own answers, so here Hera says that she calculates.
private struct CalculatingNote: View {
    var body: some View {
        VStack(spacing: Space.medium) {
            BuddyFigure(mood: .thinking, size: 64)
            Text(tr("Hera is calculating", "Hera rechnet")).font(.headline).foregroundStyle(Palette.text)
            ProgressView()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.large)
        .accessibilityElement(children: .combine)
    }
}
