import SwiftUI
import HeraCore

/// Name, length, what it does and what you get from it.
struct ProgramHeader: View {
    let stored: StoredProgram

    var body: some View {
        let program = stored.program
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: stored.category.symbol, tint: stored.category.tint, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(program.title).font(.title2.weight(.bold)).foregroundStyle(Palette.text)
                    Text(facts(program)).font(.subheadline).foregroundStyle(Palette.label)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if !program.summary.isEmpty {
                Text(program.summary).font(.body).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
            if !program.goal.isEmpty {
                Label { Text(program.goal).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "target").foregroundStyle(stored.category.tint) }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.text)
            }
        }
        .padding(.top, Space.small)
        .padding(.horizontal, 4)
    }

    private func facts(_ program: Program) -> String {
        var parts = [stored.category.title, program.lengthText]
        let sessions = Set(program.items(of: .session).map { $0.key.lowercased() }).count
        if sessions > 0 { parts.append(sessions == 1 ? tr("1 kind of session", "1 Art von Einheit") : tr("\(sessions) kinds of sessions", "\(sessions) Arten von Einheiten")) }
        return parts.joined(separator: " · ")
    }
}

/// Pick the first day and go. Also the way back into a program that was stopped or is done.
struct ProgramStartCard: View {
    let stored: StoredProgram
    @Binding var start: DayKey

    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                if stored.isOver, let active = stored.active {
                    Label(active.stateText(today: DayKey(Date())), systemImage: "checkmark.circle.fill").font(.subheadline.weight(.medium)).foregroundStyle(Palette.better)
                }
                DatePicker(selection: date, in: range, displayedComponents: .date) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("First day", "Erster Tag")).font(.headline).foregroundStyle(Palette.text)
                        Text(hint).font(.footnote).foregroundStyle(Palette.label)
                    }
                }
                Button { app.store.start(stored.program, on: start) } label: {
                    Label(buttonTitle, systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Palette.accent)
                .sensoryFeedback(.success, trigger: stored.isGoingOn) { _, isGoingOn in isGoingOn }
            }
        }
    }

    private var date: Binding<Date> { Binding { start.start().addingTimeInterval(12 * 3_600) } set: { start = DayKey($0) } }

    /// Four weeks back, for somebody who has already begun on paper.
    private var range: ClosedRange<Date> {
        let today = DayKey(Date())
        return (today - 28).start()...(today + 365).end()
    }

    private var buttonTitle: String { stored.isOver ? tr("Start again", "Noch einmal starten") : tr("Start the program", "Programm starten") }

    private var hint: String {
        let today = DayKey(Date())
        let first = HeraFormat.relativeDay(start, today: today)
        let from: String = start == today + 1 ? tr("Tomorrow", "Morgen") : start > today + 1 ? "\(HeraFormat.weekday(start.weekday)), \(HeraFormat.day(start))" : first
        guard let days = stored.program.days else { return from }
        return tr("\(from), until \(HeraFormat.day(start + days - 1))", "\(from), bis \(HeraFormat.day(start + days - 1))")
    }
}

/// Where the program is and everything that can be done with it: pause, a week off, go on, stop.
struct ProgramRunCard: View {
    let stored: StoredProgram

    @Environment(AppModel.self) private var app

    var body: some View {
        let today = DayKey(Date())
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                if let active = stored.active { state(active, today: today) }
                if stored.run?.nextPause(from: today) != nil { resume } else { controls(today: today) }
            }
        }
    }

    @ViewBuilder private func state(_ active: ActiveProgram, today: DayKey) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(active.stateText(today: today)).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).contentTransition(.numericText())
            Spacer(minLength: Space.small)
            if let last = active.run.lastDay(of: active.program, today: today) {
                Text(tr("until \(HeraFormat.day(last))", "bis \(HeraFormat.day(last))")).font(.footnote).foregroundStyle(Palette.label)
            }
        }
        if let share = active.timeShare(today: today) {
            FitnessGoalBar(share: share, colors: [stored.category.tint.opacity(0.6), stored.category.tint])
        }
        if let pause = active.run.pause(on: today) {
            Label(pauseText(pause), systemImage: pause.reason.symbol).font(.subheadline).foregroundStyle(Palette.label)
        }
    }

    private func pauseText(_ pause: ProgramPause) -> String {
        guard let end = pause.to else { return tr("It goes on where you stopped, as soon as you want.", "Es geht weiter, wo du aufgehört hast, sobald du willst.") }
        let back = end + 1
        return tr("It continues by itself on \(HeraFormat.weekday(back.weekday)), \(HeraFormat.day(back)).", "Es geht von selbst weiter: \(HeraFormat.weekday(back.weekday)), \(HeraFormat.day(back)).")
    }

    private var resume: some View {
        Button { app.resumeProgram(stored) } label: {
            Label(tr("Go on today", "Heute weitermachen"), systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(Palette.accent)
    }

    @ViewBuilder private func controls(today: DayKey) -> some View {
        if let start = stored.run?.start, start > today {
            Button { app.store.start(stored.program, on: today) } label: { Label(tr("Begin today instead", "Schon heute beginnen"), systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 28) }
                .modifier(ProgramSideButton())
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.small) { pauseMenu; skipButton }
                VStack(spacing: Space.small) { pauseMenu; skipButton }
            }
        }
    }

    private var pauseMenu: some View {
        Menu {
            Button(tr("I need a break", "Ich brauche eine Pause"), systemImage: DayMode.rest.symbol) { app.pauseProgram(stored, reason: .rest) }
            Button(tr("I am sick", "Ich bin krank"), systemImage: DayMode.sick.symbol) { app.pauseProgram(stored, reason: .sick) }
            Button(tr("I am travelling", "Ich bin unterwegs"), systemImage: DayMode.travel.symbol) { app.pauseProgram(stored, reason: .travel) }
        } label: {
            Label(tr("Pause", "Pausieren"), systemImage: "pause.fill").frame(maxWidth: .infinity, minHeight: 28)
        }
        .modifier(ProgramSideButton())
    }

    private var skipButton: some View {
        Button { app.skipProgramWeek(stored) } label: {
            Label(tr("Skip a week", "Woche aussetzen"), systemImage: "calendar.badge.minus").frame(maxWidth: .infinity, minHeight: 28)
        }
        .modifier(ProgramSideButton())
    }
}

private struct ProgramSideButton: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.subheadline.weight(.medium)).lineLimit(1).buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Palette.accent)
    }
}

/// What the program wants today, ready to tick off, and what its rules have to say.
struct ProgramTodayCard: View {
    let stored: StoredProgram
    let notes: [ProgramDay.Note]

    @Environment(AppModel.self) private var app

    var body: some View {
        let items = app.agenda(on: DayKey(Date())).items.filter { $0.program == stored.id }
        if !items.isEmpty || !notes.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Today", "Heute"), detail: count(items))
                HeraCard(padding: Space.medium) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(notes, id: \.self) { note in row(note) }
                        ForEach(items) { item in PlanRow(item: item) }
                    }
                }
            }
        }
    }

    private func count(_ items: [PlannedItem]) -> String? {
        let counted = app.agenda(on: DayKey(Date())).counted.filter { $0.program == stored.id }
        guard !counted.isEmpty else { return nil }
        let done = counted.count { $0.state == .done }
        return tr("\(done) of \(counted.count) done", "\(done) von \(counted.count) erledigt")
    }

    private func row(_ note: ProgramDay.Note) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                if !note.text.isEmpty { Text(note.text).font(.subheadline).foregroundStyle(Palette.text) }
                Text(note.evidence.map(\.text).joined(separator: " · ")).font(.footnote).foregroundStyle(Palette.label)
            }
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "sparkles").foregroundStyle(Palette.accent)
        }
        .padding(.vertical, Space.small)
        .padding(.leading, 10)
        .accessibilityElement(children: .combine)
    }
}
