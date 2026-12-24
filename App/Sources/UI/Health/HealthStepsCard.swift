import SwiftUI
import HeraCore

/// Up to three things that would move the Health Score, each with one button. Nothing at all when there is nothing to say.
struct HealthStepsCard: View {
    let steps: [HealthStep]

    var body: some View {
        if !steps.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Next steps", "Nächste Schritte"))
                RowCard {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        ForEach(steps) { step in
                            if step.id != steps.first?.id { Hairline() }
                            HealthStepRow(step: step)
                        }
                    }
                }
                Text(tr("+ is what I expect after four weeks if everything else stays the same.", "+ ist, was ich nach vier Wochen erwarte, wenn sonst alles gleich bleibt."))
                    .font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct HealthStepRow: View {
    let step: HealthStep

    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isReminding = false

    var body: some View {
        HStack(alignment: .top, spacing: Space.medium) {
            if !typeSize.isAccessibilitySize { SymbolBadge(symbol: step.part.symbol, tint: step.part.pillar.ink) }
            VStack(alignment: .leading, spacing: Space.small) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(step.title.text).font(.headline).foregroundStyle(Palette.text)
                    Text(step.text.text).font(.subheadline).foregroundStyle(Palette.body)
                    Text(verbatim: "\(step.part.pillar.title) \(gain) · \(tr("28 d", "28 T"))").font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(Palette.label)
                        .accessibilityLabel(tr("\(step.part.pillar.title), \(gain) points after four weeks", "\(step.part.pillar.title), \(gain) Punkte nach vier Wochen"))
                    if let goal = step.goal {
                        Pill(text: goal.text, symbol: "target", tint: step.part.pillar.ink)
                            .accessibilityLabel(tr("Fits your goal \(goal.text)", "Passt zu deinem Ziel \(goal.text)"))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                buttons
            }
            Spacer(minLength: 0)
        }
        .confirmationDialog(tr("Remind you every week?", "Jede Woche erinnern?"), isPresented: $isReminding, titleVisibility: .visible) {
            if case .reminder(let text) = step.action {
                Button(weekly.title) {
                    Task { await app.buddy.remind(HeraChange.Reminder(text: text.text, time: weekly.time, day: nil, weekdays: [weekly.weekday])) }
                }
            }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            if case .reminder(let text) = step.action { Text(text.text) }
        }
    }

    private var gain: String { HeraFormat.signed(step.gain, decimals: 1) }

    // MARK: What to do

    @ViewBuilder private var buttons: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: Space.medium))
        // What the Mac shows is a copy: there only pages open.
        if !app.health.isMirror || opensPage {
            layout {
                Button(actionTitle, action: act).buttonStyle(.hera)
                if !app.health.isMirror {
                    Button(tr("Not now", "Nicht jetzt"), action: putAway)
                        .font(.subheadline.weight(.medium)).buttonStyle(.plain).foregroundStyle(Palette.label)
                        .frame(minHeight: 44).contentShape(.rect)
                        .accessibilityHint(tr("Comes back in four weeks at the earliest", "Kommt frühestens in vier Wochen wieder"))
                }
            }
        }
    }

    private var opensPage: Bool {
        switch step.action {
        case .program, .session, .metric: true
        case .goal, .question, .sister, .reminder: false
        }
    }

    private var actionTitle: String {
        switch step.action {
        case .program: tr("Look at the program", "Programm ansehen")
        case .session: tr("Choose a session", "Einheit wählen")
        case .goal(let metric, _): goal(for: metric) == nil ? tr("Make it a goal", "Als Ziel setzen") : tr("Look at the goal", "Ziel ansehen")
        case .question(let id): isAsked(id) ? tr("Open journal", "Journal öffnen") : tr("Ask me", "Frag mich danach")
        case .sister(let app, _): tr("Open \(app.name)", "\(app.name) öffnen")
        case .metric: tr("Take a look", "Ansehen")
        case .reminder: tr("Remind me", "Erinnere mich")
        }
    }

    private func act() {
        switch step.action {
        case .program(let key): app.open(.program(key: key))
        case .session: app.open(.startSession)
        case .goal(let metric, let value): if let known = goal(for: metric) { app.open(.goal(key: known.key)) } else { setGoal(metric, value) }
        case .question(let id): if isAsked(id) { app.show(.journal) } else { ask(id) }
        case .sister(let sibling, let url):
            openURL(url) { isOpen in
                if !isOpen { app.toasts.show(tr("\(sibling.name) didn't open", "\(sibling.name) ging nicht auf"), symbol: "exclamationmark.triangle.fill") }
            }
        case .metric(let metric): app.open(.metric(metric))
        case .reminder: isReminding = true
        }
    }

    private func goal(for metric: MetricID) -> StoredPlan<GoalPlan>? { app.store.goals.first { $0.content.metric == metric && !$0.isFinished } }

    private func setGoal(_ metric: MetricID, _ value: Double) {
        let store = app.store, key = "goal-\(metric.rawValue)-\(UUID().uuidString.prefix(8).lowercased())"
        store.saveGoal(GoalPlan(key: key, title: metric.title, metric: metric, goal: ValueGoal(.atLeast, value)))
        store.tell(tr("New goal: \(metric.text(value))", "Neues Ziel: \(metric.text(value))"), symbol: "target") {
            if let saved = store.goals.first(where: { $0.key == key }) { store.deletePlan(saved.id) }
        }
    }

    private func isAsked(_ id: String) -> Bool { app.store.factors[id].map(app.store.isOn) ?? true }

    private func ask(_ id: String) {
        guard let factor = app.store.factors[id] else { return }
        let store = app.store
        withAnimation(.snappy) { store.setOn(true, factor: factor) }
        store.tell(tr("I'll ask you in the journal", "Ich frage dich im Journal danach"), symbol: factor.symbol) { store.setOn(false, factor: factor) }
    }

    private func putAway() {
        let store = app.store, id = step.id.rawValue
        withAnimation(.snappy) { store.updatePerson { $0.health.notNow[id] = DayKey(Date()) + 28 } }
        store.tell(tr("Put away for four weeks", "Für vier Wochen weggelegt"), symbol: "tray.and.arrow.down") {
            store.updatePerson { $0.health.notNow[id] = nil }
        }
    }

    /// People in the middle of the week, when there is still time to ask somebody. The green on Saturday morning.
    private var weekly: (weekday: Int, time: ClockTime, title: String) {
        step.id == .nature ? (6, ClockTime(minutes: 600), tr("Saturdays at 10:00", "Samstags um 10:00"))
            : (3, ClockTime(minutes: 1_080), tr("Wednesdays at 18:00", "Mittwochs um 18:00"))
    }
}

// MARK: - What's missing

/// The few things that would tell Hera the most, with one tap each. Never a reproach: what isn't known has no weight.
struct HealthMissing: View {
    let standing: HealthStanding

    @Environment(AppModel.self) private var app
    @State private var isAsking = false

    private enum Gap: Hashable { case person, questionnaire, soul, night, pressure }

    var body: some View {
        let gaps = app.health.isMirror ? [] : Array(self.gaps.prefix(3))
        if !gaps.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("What's missing", "Was noch fehlt"), detail: tr("It counts as unknown, never as zero.", "Es zählt als unbekannt, nie als null."))
                StartCard {
                    VStack(spacing: 0) {
                        ForEach(gaps, id: \.self) { gap in
                            if gap != gaps.first { Hairline().padding(.leading, 48) }
                            row(gap)
                        }
                    }
                }
            }
            .confirmationDialog(tr("Ask about this in the journal?", "Im Journal danach fragen?"), isPresented: $isAsking, titleVisibility: .visible) {
                Button(tr("Ask me", "Frag mich danach")) { app.askForSoul() }
                Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
            } message: {
                Text(app.soulQuestions.map(\.title.text).joined(separator: "\n"))
            }
        }
    }

    private var gaps: [Gap] {
        let person = app.store.person
        var gaps: [Gap] = []
        if person.profile.birthDay == nil || person.profile.sex == nil { gaps.append(.person) }
        if person.answers.isEmpty { gaps.append(.questionnaire) }
        if (standing[.soul]?.coverage ?? 0) < 0.6, !person.health.leftOut.contains(HealthPillar.soul.rawValue), !app.soulQuestions.isEmpty { gaps.append(.soul) }
        if standing[.sleep]?.value == nil, !person.health.leftOut.contains(StandingPartID.sleep.rawValue) { gaps.append(.night) }
        if app.health[.systolic].isEmpty { gaps.append(.pressure) }
        return gaps
    }

    @ViewBuilder private func row(_ gap: Gap) -> some View {
        switch gap {
        case .person:
            button("person.text.rectangle", tr("Birthday and sex", "Geburtsdatum und Geschlecht"),
                   tr("Fitness and body values are compared with people like you", "Fitness und Körperwerte vergleiche ich mit Menschen wie dir")) { app.open(.profile) }
        case .questionnaire:
            button("checklist", tr("A few questions about you", "Ein paar Fragen zu dir"),
                   tr("The questionnaire fills in what no watch measures", "Der Fragebogen ergänzt, was keine Uhr misst")) { app.open(.questionnaire) }
        case .soul:
            button(HealthPillar.soul.symbol, tr("Questions for Soul", "Fragen für Seele"),
                   tr("One tap each in the evening", "Abends je ein Tipp")) { isAsking = true }
        case .night:
            button("moon.zzz", tr("Your nights", "Deine Nächte"),
                   tr("With a watch or a ring, or enter your night yourself", "Mit Uhr oder Ring, oder trag deine Nacht selbst ein")) { app.open(.sleepNote(DayKey(Date()))) }
        case .pressure:
            button("heart.text.clipboard", tr("Blood pressure", "Blutdruck"),
                   tr("One measurement at home is enough to start", "Für den Anfang reicht eine Messung zu Hause")) { app.open(.newMeasurement(.systolic)) }
        }
    }

    private func button(_ symbol: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { StartRow(symbol: symbol, tint: Palette.info, title: title, detail: detail) }.buttonStyle(.plain)
    }
}

extension AppModel {
    /// Of the four questions Soul stands on, the ones nobody asks yet.
    var soulQuestions: [JournalFactor] {
        ["worthwhile", "gratitude", "socialTime", "natureTime"].compactMap { store.factors[$0] }.filter { !store.isOn($0) }
    }

    func askForSoul() {
        let store = self.store, questions = soulQuestions
        withAnimation(.snappy) { questions.forEach { store.setOn(true, factor: $0) } }
        store.tell(tr("I'll ask you in the journal", "Ich frage dich im Journal danach"), symbol: "book.fill") { questions.forEach { store.setOn(false, factor: $0) } }
    }
}
