import SwiftUI
import BinisoftKit
import HeraCore

extension ImportReview.Item {
    /// Something to look into before saving: a program, a session with its steps, or a gym session with its sets.
    var hasPage: Bool {
        switch content {
        case .strength: true
        case .record(.program), .record(.session): true
        case .record, .lab: false
        }
    }
}

/// The content of one entry, before it is saved.
struct ImportItemPage: View {
    let item: ImportReview.Item

    var body: some View {
        switch item.content {
        case .record(.program(let program)): ImportProgramPage(program: program)
        case .record(.session(let session)): ImportSessionPage(session: session)
        case .strength(let session): ImportStrengthPage(session: session)
        case .record, .lab:
            HeraPage { HeraCard { ValueRow(title: item.title, value: item.detail) } }.navigationTitle(item.title).inlineNavigationTitle()
        }
    }
}

// MARK: - A program

private struct ImportProgramPage: View {
    let program: Program

    /// Versions of one part for different weeks stand below each other.
    private func parts(_ kind: ItemKind) -> [ProgramItem] { program.items.filter { $0.kind == kind } }

    var body: some View {
        HeraPage(spacing: Space.section) {
            about
            if !program.phases.isEmpty { phases }
            ForEach(ItemKind.allCases, id: \.self) { kind in
                let items = parts(kind)
                if !items.isEmpty { list(kind, items) }
            }
            if !program.targets.isEmpty { targets }
            if !program.rules.isEmpty { rules }
        }
        .navigationTitle(program.title)
        .inlineNavigationTitle()
    }

    private var about: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                if !program.summary.isEmpty { StartText(program.summary) }
                if !program.goal.isEmpty { ValueRow(title: tr("Goal", "Ziel"), value: program.goal) }
                ValueRow(title: tr("Length", "Dauer"), value: length)
                if !program.author.isEmpty { ValueRow(title: tr("Made by", "Erstellt von"), value: program.author) }
                if !program.note.isEmpty { Text(program.note).font(.footnote).foregroundStyle(Palette.label) }
            }
        }
    }

    private var length: String {
        guard let days = program.days else { return tr("Open end", "Ohne Ende") }
        guard let weeks = program.weekCount, days % 7 == 0 else { return tr("\(days) days", "\(days) Tage") }
        return weeks == 1 ? tr("1 week", "1 Woche") : tr("\(weeks) weeks", "\(weeks) Wochen")
    }

    private var phases: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Phases", "Phasen"))
            StartList(items: program.phases, inset: Space.large) { phase in
                VStack(alignment: .leading, spacing: 2) {
                    Text(phase.title.isEmpty ? phase.key : phase.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(ImportWords.weeks(phase.weeks)).font(.footnote).foregroundStyle(Palette.label)
                    if !phase.text.isEmpty { Text(phase.text).font(.footnote).foregroundStyle(Palette.body) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Space.small)
            }
        }
    }

    private func list(_ kind: ItemKind, _ items: [ProgramItem]) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(ImportWords.title(kind))
            StartList(items: items) { item in
                if item.kind == .session || !item.text.isEmpty {
                    NavigationLink { ImportSessionPage(session: item) } label: { row(item, trailing: "chevron.right") }.buttonStyle(.plain)
                } else {
                    row(item, trailing: nil)
                }
            }
        }
    }

    private func row(_ item: ProgramItem, trailing: String?) -> some View {
        StartRow(symbol: item.symbol, tint: trailing == nil ? Palette.label : Palette.accent, title: item.title.isEmpty ? item.kind.title : item.title, detail: ImportWords.when(item, in: program), trailing: trailing)
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Targets", "Zielwerte"))
            StartList(items: program.targets, inset: Space.large) { target in
                VStack(alignment: .leading, spacing: 2) {
                    Text(target.summary).font(.subheadline).foregroundStyle(Palette.text)
                    if !target.text.isEmpty { Text(target.text).font(.footnote).foregroundStyle(Palette.label) }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Rules", "Regeln"), detail: tr("They change the day by your values. Hera tells you each time.", "Sie passen den Tag an deine Werte an. Hera sagt es dir jedes Mal."))
            StartList(items: program.rules, inset: 60) { rule in
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: "arrow.triangle.branch", tint: Palette.info)
                    Text(rule.text.isEmpty ? rule.conditions.map(ImportWords.condition).joined(separator: tr(" and ", " und ")) : rule.text)
                        .font(.subheadline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Space.small)
                .frame(minHeight: 48)
            }
        }
    }
}

// MARK: - A session

/// Steps, times and every word the voice will say.
private struct ImportSessionPage: View {
    let session: ProgramItem

    private var spoken: String { SpeechScript.plainText(session.guide.say) }

    var body: some View {
        HeraPage(spacing: Space.section) {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    if !session.text.isEmpty { StartText(session.text) }
                    if let activity = session.activity { ValueRow(title: tr("Kind", "Art"), value: activity.title, symbol: session.symbol) }
                    if let seconds = session.plannedSeconds { ValueRow(title: tr("Length", "Dauer"), value: PlanDuration.about(seconds)) }
                    if let intensity = session.intensity { ValueRow(title: tr("Intensity", "Intensität"), value: intensity.title) }
                    if !session.amount.isEmpty { ValueRow(title: tr("Amount, as written in the file", "Menge, wie in der Datei"), value: session.amount) }
                    if let style = session.guide.style { ValueRow(title: tr("Voice", "Stimme"), value: style.title) }
                    if let sound = session.guide.sound { ValueRow(title: tr("Sound", "Klang"), value: sound.title) }
                    if !session.note.isEmpty { Text(session.note).font(.footnote).foregroundStyle(Palette.label) }
                }
            }
            if !spoken.isEmpty {
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(tr("What the voice says", "Was die Stimme sagt"))
                    HeraCard { ImportSpoken(text: spoken) }
                }
            }
            if !session.steps.isEmpty { steps }
        }
        .navigationTitle(session.title.isEmpty ? session.kind.title : session.title)
        .inlineNavigationTitle()
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Steps", "Schritte"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    ForEach(Array(session.steps.enumerated()), id: \.offset) { index, step in
                        if index > 0 { Hairline() }
                        ImportStepRow(number: index + 1, step: step)
                    }
                }
            }
        }
    }
}

private struct ImportStepRow: View {
    let number: Int
    let step: ProgramStep

    private var spoken: String { SpeechScript.plainText(step.guide.say) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            StartStep(number: number, title: step.title.isEmpty ? step.kind.title : step.title, text: step.text)
            VStack(alignment: .leading, spacing: Space.small) {
                if !facts.isEmpty { Text(facts).font(.footnote).monospacedDigit().foregroundStyle(Palette.label) }
                if !spoken.isEmpty { ImportSpoken(text: spoken) }
            }
            .padding(.leading, 40)
        }
    }

    private var facts: String {
        var parts: [String] = []
        if let seconds = step.seconds { parts.append(PlanDuration.text(seconds)) }
        if let count = step.count { parts.append(tr("\(count) times", "\(count)-mal")) }
        if let rounds = step.rounds, rounds > 1 { parts.append(tr("\(rounds) rounds", "\(rounds) Runden")) }
        if let breath = step.breath { parts.append(breath.title) }
        if let intensity = step.intensity { parts.append(intensity.title) }
        if let metric = step.metric { parts.append(metric.title) }
        if !step.options.isEmpty { parts.append(step.options.joined(separator: " / ")) }
        return parts.joined(separator: " · ")
    }
}

private struct ImportSpoken: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Image(systemName: "waveform").font(.footnote).foregroundStyle(Palette.label).accessibilityLabel(tr("Spoken", "Gesprochen"))
            Text(text).font(.subheadline).italic().foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - A gym session

private struct ImportStrengthPage: View {
    let session: StrengthSession

    private struct Exercise: Identifiable {
        let id: Int
        let name: String
        var sets: [StrengthSession.SetEntry]
    }

    /// In the order of the training.
    private var exercises: [Exercise] {
        var result: [Exercise] = []
        for entry in session.sets {
            if let index = result.firstIndex(where: { $0.name == entry.exercise }) { result[index].sets.append(entry) } else {
                result.append(Exercise(id: result.count, name: entry.exercise, sets: [entry]))
            }
        }
        return result
    }

    var body: some View {
        HeraPage(spacing: Space.section) {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ValueRow(title: tr("Day", "Tag"), value: HeraFormat.day(DayKey(session.start), withYear: true))
                    ValueRow(title: tr("Length", "Dauer"), value: HeraFormat.duration(minutes: (session.end.timeIntervalSince(session.start) / 60).rounded()))
                    if let effort = session.effort { ValueRow(title: tr("Effort", "Anstrengung"), value: tr("\(HeraFormat.number(effort)) of 10", "\(HeraFormat.number(effort)) von 10")) }
                }
            }
            ForEach(exercises) { exercise in
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(exercise.name, detail: muscles(exercise))
                    HeraCard {
                        VStack(spacing: Space.small) {
                            ForEach(Array(exercise.sets.enumerated()), id: \.offset) { index, entry in
                                ValueRow(title: title(entry, index), value: value(entry))
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(session.title.isEmpty ? tr("Gym session", "Krafttraining") : session.title)
        .inlineNavigationTitle()
    }

    private func muscles(_ exercise: Exercise) -> String? {
        let names = (exercise.sets.first?.muscles ?? []).map(\.muscle.title)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    private func title(_ entry: StrengthSession.SetEntry, _ index: Int) -> String {
        switch entry.kind {
        case .warmup: tr("Set \(index + 1), warm-up", "Satz \(index + 1), Aufwärmen")
        case .working: tr("Set \(index + 1)", "Satz \(index + 1)")
        case .drop: tr("Set \(index + 1), drop set", "Satz \(index + 1), Dropsatz")
        case .failure: tr("Set \(index + 1), to failure", "Satz \(index + 1), bis nichts mehr ging")
        }
    }

    private func value(_ entry: StrengthSession.SetEntry) -> String {
        let weight = entry.weightKg.map { HeraFormat.number($0, decimals: $0 == $0.rounded() ? 0 : 1) + "\u{00A0}kg" }
        let reps = entry.reps.map { "\($0)×" }
        return [reps, weight].compactMap { $0 }.joined(separator: " ")
    }
}

// MARK: - Words

private enum ImportWords {
    static func title(_ kind: ItemKind) -> String {
        switch kind {
        case .session: tr("Sessions", "Einheiten")
        case .habit: tr("Habits", "Gewohnheiten")
        case .supplement: tr("Supplements", "Nahrungsergänzung")
        case .reminder: tr("Reminders", "Erinnerungen")
        case .card: tr("To read", "Zum Lesen")
        case .test: tr("Tests", "Tests")
        }
    }

    static func weeks(_ weeks: WeekSet) -> String {
        let text = weeks.code.replacingOccurrences(of: "/", with: ", ")
        return weeks.count == 1 ? tr("Week \(text)", "Woche \(text)") : tr("Weeks \(text)", "Wochen \(text)")
    }

    /// "Mon, Wed · Morning · Weeks 1-4".
    static func when(_ item: ProgramItem, in program: Program) -> String {
        var parts = [item.schedule.days.title]
        parts += item.schedule.times.map(\.title)
        if let weeks = item.schedule.weeks { parts.append(ImportWords.weeks(weeks)) }
        if let key = item.schedule.phase { parts.append(program.phases.first { $0.key == key }?.title ?? key) }
        if item.kind == .session, let seconds = item.plannedSeconds { parts.append(PlanDuration.about(seconds)) }
        if item.isOptional { parts.append(tr("optional", "freiwillig")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func condition(_ condition: RuleCondition) -> String {
        switch condition {
        case .mode(let mode): RuleEvidence.mode(mode).text
        case .metric(let metric, _, let goal): "\(metric.title): \(goal.text(metric))"
        }
    }
}
