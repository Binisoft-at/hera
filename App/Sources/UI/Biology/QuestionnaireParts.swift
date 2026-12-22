import SwiftUI
import HeraCore

/// The first page: a welcome the first time, later the list of topics with what is open.
struct QuestionnaireStart: View {
    let states: [QuestionBlockState]
    let isFirstTime: Bool
    let open: (Int) -> Void
    let start: () -> Void

    private var isComplete: Bool { states.allSatisfy(\.isDone) }

    var body: some View {
        HeraPage(spacing: Space.large) {
            if isFirstTime { welcome } else { overview }
            topics
            Text(tr("Biological Age is an estimate for motivation, not a medical result.",
                    "Das biologische Alter ist eine Schätzung zur Motivation, kein medizinischer Befund."))
                .font(.footnote).foregroundStyle(Palette.label).padding(.horizontal, 4)
        }
        .safeAreaInset(edge: .bottom) { if isFirstTime || !isComplete { bar } }
    }

    private var bar: some View {
        Button(action: start) {
            Text(isFirstTime ? tr("Let's start", "Los geht's") : tr("Continue", "Weitermachen"))
                .font(.headline).foregroundStyle(Palette.onAccent).frame(maxWidth: .infinity, minHeight: 30)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(Palette.accent)
        .frame(maxWidth: 560)
        .padding(.horizontal, Space.large)
        .padding(.vertical, Space.small)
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
            SymbolBadge(symbol: symbol)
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
        HStack(spacing: Space.medium) {
            BuddyFigure(mood: isComplete ? .celebrating : .idle, size: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(isComplete ? tr("Everything is answered", "Alles ist beantwortet") : tr("Good to see you again", "Schön, dass du wieder da bist"))
                    .font(.headline).foregroundStyle(Palette.text)
                Text(isComplete ? tr("Tap a topic to change something.", "Tippe auf ein Thema, wenn sich etwas geändert hat.") : tr("A few questions are still open.", "Ein paar Fragen sind noch offen."))
                    .font(.subheadline).foregroundStyle(Palette.label)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, Space.medium)
        .accessibilityElement(children: .combine)
    }

    private var topics: some View {
        HeraCard(padding: Space.medium) {
            VStack(spacing: 0) {
                ForEach(Array(states.enumerated()), id: \.element.id) { index, state in
                    if index > 0 { Hairline() }
                    Button { open(index) } label: { topic(state) }.buttonStyle(.plain)
                }
            }
        }
    }

    private func topic(_ state: QuestionBlockState) -> some View {
        // In line with the title: some answers need three or four lines.
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Image(systemName: symbol(state)).font(.title3).foregroundStyle(state.isDone ? Palette.better : state.due.isEmpty ? Palette.axis : Palette.info)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.block.title.text).font(.body).foregroundStyle(Palette.text)
                if !isFirstTime, let summary = state.summary {
                    Text(summary).font(.footnote).foregroundStyle(Palette.label)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            Text(note(state)).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
        }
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
        return state.isDone ? "" : tr("\(state.answered) of \(state.total)", "\(state.answered) von \(state.total)")
    }
}

/// The closing moment: Hera thinks for a second, then the number, and what would make it surer.
struct QuestionnaireResult: View {
    let done: () -> Void

    @Environment(AppModel.self) private var app
    /// A short pause, so the new number is the one from these answers.
    @State private var hasWaited = false

    private var isReady: Bool { hasWaited && app.health.phase == .ready && !app.health.isCalculating }

    var body: some View {
        HeraPage(spacing: Space.large) {
            if isReady { answer } else { HeraCard { CalculatingNote(progress: app.health.progress) }.padding(.top, Space.section) }
        }
        .animation(.snappy, value: isReady)
        .safeAreaInset(edge: .bottom) { bar }
        .sensoryFeedback(.success, trigger: isReady) { _, new in new }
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
        .padding(.horizontal, Space.large)
        .padding(.vertical, Space.small)
    }

    @ViewBuilder private var answer: some View {
        if let result = app.health.currentBioAge {
            if result.isUrgent {
                UrgentPressureCard()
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
                if !result.gaps.isEmpty { surer(result) }
            } else {
                BioMissingCard(result: result).transition(.opacity)
            }
        } else {
            HeraCard {
                EmptyHint(symbol: "checkmark.circle", title: tr("Your answers are saved", "Deine Antworten sind gespeichert"),
                          message: tr("Your first number comes as soon as your watch has some days of data.", "Deine erste Zahl kommt, sobald deine Uhr ein paar Tage Daten hat."))
            }
        }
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
