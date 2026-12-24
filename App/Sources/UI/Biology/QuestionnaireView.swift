import SwiftUI
import BinisoftKit
import HeraCore

/// The questionnaire: one screen per topic, large answers, nothing has to be answered. Every step is saved at once.
struct QuestionnaireView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var answers = BioAnswers()
    /// What the store has. Only differences are written.
    @State private var saved = BioAnswers()
    /// Filled in from the measured values and the profile when the page opened.
    @State private var known: [BioQuestionID: BioAnswer] = [:]
    @State private var page = Page.start
    @State private var isForward = true
    @State private var isLoaded = false
    @FocusState private var focus: String?

    private enum Page: Hashable {
        case start
        case block(Int)
        case result
    }

    private let flow = BioQuestionnaire.standard
    /// Answers count for the day the calculation works with; until four in the morning that is still yesterday.
    private var today: DayKey { BioWeek.day(at: Date()) }

    var body: some View {
        VStack(spacing: 0) {
            if case .block(let index) = page {
                QuestionProgress(step: index, count: flow.blocks.count).padding(.horizontal, Space.page).padding(.vertical, Space.small)
            }
            content
        }
        .background(Palette.background.ignoresSafeArea())
        .respectsReduceMotion()
        .navigationTitle(title)
        .inlineNavigationTitle()
        .onAppear(perform: load)
        .onDisappear(perform: keep)
        .onChange(of: scenePhase) { _, phase in if phase != .active { keep() } }
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("Done", "Fertig")) { focus = nil }
            }
        }
        #endif
    }

    private var title: String {
        switch page {
        case .start: tr("My answers", "Meine Antworten")
        case .block(let index): flow.blocks.indices.contains(index) ? flow.blocks[index].title.text : ""
        case .result: tr("Thank you", "Danke")
        }
    }

    @ViewBuilder private var content: some View {
        if app.health.isMirror {
            HeraPage { HeraCard { MirrorHint() } }
        } else if flow.blocks.isEmpty {
            HeraPage {
                HeraCard {
                    EmptyHint(symbol: "exclamationmark.triangle", title: tr("The questions are missing", "Die Fragen fehlen"),
                              message: BioTexts.missing(.unavailable) ?? "", hera: .supportive)
                }
            }
        } else {
            switch page {
            case .start:
                QuestionnaireStart(states: flow.states(answers, on: today), isFirstTime: !answers.hasOwnAnswers, open: { go(to: .block($0)) }, start: start)
            case .block(let index):
                if flow.blocks.indices.contains(index) { block(index).id(index).transition(turn) }
            case .result:
                QuestionnaireResult(done: { dismiss() }).transition(.opacity)
            }
        }
    }

    // MARK: One screen

    private func block(_ index: Int) -> some View {
        let block = flow.blocks[index]
        let questions = flow.questions(in: block.id, for: answers)
        let due = Set(flow.due(answers, on: today))
        return HeraPage {
            ForEach(Array(questions.enumerated()), id: \.element.id) { position, question in
                QuestionCard(question: question, answers: $answers, today: today,
                             showsReason: position == 0 || questions[position - 1].why != question.why,
                             isDue: due.contains(question.id), isPrefilled: isPrefilled(question.id), focus: $focus)
                    .transition(.opacity)
            }
            if block.id == "mind", answers.needsKindWords {
                // Next to the questions she only stands here, and not while the keyboard is up.
                SupportCard(showsHera: focus == nil).transition(.opacity)
            }
            if block.id == "person", answers.birthDay == nil {
                NoteLine(symbol: "info.circle", text: tr("Without your birthday Hera can't calculate a Biological Age.", "Ohne deinen Geburtstag kann Hera kein biologisches Alter berechnen."))
                    .padding(.horizontal, 4)
            }
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .safeAreaInset(edge: .bottom) { bar(index, questions: questions, isDue: questions.contains { due.contains($0.id) }) }
    }

    private func bar(_ index: Int, questions: [BioQuestion], isDue: Bool) -> some View {
        let isAnswered = questions.contains { answers[$0.id] != nil }
        let word = nextWord(isAnswered: isAnswered, isDue: isDue, isLast: index == flow.blocks.count - 1)
        return HStack(spacing: Space.medium) {
            Button { back(from: index) } label: {
                Image(systemName: "chevron.left").font(.headline).frame(width: 28, height: 30)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(tr("Back", "Zurück"))
            Button { next(from: index) } label: {
                Text(word).font(.headline).foregroundStyle(Palette.onAccent).frame(maxWidth: .infinity, minHeight: 30).contentTransition(.opacity)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .tint(isAnswered ? Palette.accent : Palette.label)
        }
        .controlSize(.large)
        .frame(maxWidth: 560)
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.small)
        .animation(.snappy, value: isAnswered)
    }

    private func nextWord(isAnswered: Bool, isDue: Bool, isLast: Bool) -> String {
        if !isAnswered { return tr("Skip", "Überspringen") }
        if isDue { return tr("Still true", "Stimmt noch") }
        return isLast ? tr("Save my answers", "Antworten sichern") : tr("Next", "Weiter")
    }

    private var turn: AnyTransition { reduceMotion ? .opacity : .push(from: isForward ? .trailing : .leading) }

    private func isPrefilled(_ id: BioQuestionID) -> Bool { known[id] != nil && known[id] == answers[id] }

    // MARK: Moving

    private func go(to next: Page, forward: Bool = true) {
        focus = nil
        isForward = forward
        withAnimation(.snappy) { page = next }
    }

    /// The first time from the beginning, later at the first screen with something open.
    private func start() {
        go(to: .block(answers.hasOwnAnswers ? flow.firstOpen(answers, on: today) ?? 0 : 0))
    }

    private func next(from index: Int) {
        // Whoever goes on after "Still true?" has looked at the answers.
        let shown = Set(flow.questions(in: flow.blocks[index].id, for: answers).map(\.id))
        answers.confirm(flow.due(answers, on: today).filter(shown.contains), on: today)
        save()
        go(to: index + 1 < flow.blocks.count ? .block(index + 1) : .result)
    }

    private func back(from index: Int) {
        save()
        go(to: index > 0 ? .block(index - 1) : .start, forward: false)
    }

    // MARK: Reading and saving

    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        let person = app.store.person
        var next = person.answers
        // What was measured after the answer is what Hera calculates with, so it stands here too. A value with its own day also says more than
        // the profile, which only knows the number.
        for (id, metric) in Self.bodyValues {
            guard let latest = app.health[metric].latest(on: today, within: 365) else { continue }
            if let own = next[id], own.answeredOn >= latest.day { continue }
            next[id] = .number(rounded(latest.value, id), on: latest.day)
        }
        next.prefill(from: person.profile, on: today)
        known = next.values.filter { person.answers[$0.key] != $0.value }
        answers = next
        saved = next
    }

    private static let bodyValues: [(BioQuestionID, MetricID)] = [(.weight, .weight), (.waist, .waist)]

    /// Apple Health stores 82.40000001; the question works in steps.
    private func rounded(_ value: Double, _ id: BioQuestionID) -> Double { flow.question(id)?.scale?.clean(value) ?? value }

    /// Closing the page or leaving the app never loses an answer.
    private func keep() {
        guard isLoaded, answers != saved else { return }
        save()
    }

    private func save() {
        guard !app.health.isMirror else { return }
        let answers = answers, before = saved
        saved = answers
        app.store.updatePerson { person in
            var profile = answers.profile(updating: person.profile)
            // An old answer must not overwrite a newer weight from the scale.
            if answers[.weight] == before[.weight], person.profile.weightKg != nil { profile.weightKg = person.profile.weightKg }
            if answers[.height] == before[.height], person.profile.heightCm != nil { profile.heightCm = person.profile.heightCm }
            person.answers = answers
            person.profile = profile
        }
        // What was measured belongs into the history of the body as well.
        for (id, metric) in Self.bodyValues where answers[id]?.number != before[id]?.number {
            if let value = answers.number(id) { app.store.addMeasurement(metric, value, on: DayKey(Date()), message: false) }
        }
    }
}

/// One short line per screen, filled up to where you are.
private struct QuestionProgress: View {
    let step: Int
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(count, 1), id: \.self) { index in
                Capsule().fill(index <= step ? Palette.info : Palette.track).frame(height: 4)
            }
        }
        .frame(maxWidth: 560)
        .animation(.snappy, value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Step \(step + 1) of \(count)", "Schritt \(step + 1) von \(count)"))
    }
}
