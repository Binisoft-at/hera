import SwiftUI
import HeraCore

/// The programs that are running, with today's share. The way to all others is one tap.
struct FitnessProgramsSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Programs", "Programme"), actionTitle: tr("All programs", "Alle Programme")) { app.open(.programs) }
            if running.isEmpty { empty } else {
                ForEach(running) { stored in ProgramRunningCard(stored: stored) }
            }
        }
    }

    private var running: [StoredProgram] { app.store.programs.filter(\.isGoingOn) }

    private var empty: some View {
        HeraCard {
            EmptyHint(symbol: "flag", title: tr("No program is running", "Gerade läuft kein Programm"),
                      message: tr("A few small steps a day. Hera changes them when you are tired.", "Ein paar kleine Schritte am Tag. Hera passt sie an, wenn du müde bist."),
                      actionTitle: tr("See programs", "Programme ansehen")) { app.open(.programs) }
        }
    }
}

extension StoredProgram {
    /// Running, paused or waiting for its first day. A program that reached its last day is over, even if nobody closed it.
    var isGoingOn: Bool {
        guard isRunning, let run else { return false }
        return !run.isCompleted(program, today: DayKey(Date()))
    }

    /// Stopped, or done to the end.
    var isOver: Bool { run != nil && !isGoingOn && state != .library }

    var category: ProgramCategory { ProgramCategory(program) }
}

extension ProgramCategory {
    var tint: Color {
        switch self {
        case .endurance: ScoreKind.strain.ink
        case .strength: ScoreKind.energy.ink
        case .everyday: ScoreKind.recovery.ink
        case .sleep: ScoreKind.sleep.ink
        case .calm: ScoreKind.stress.ink
        case .nutrition: ScoreKind.nutrition.ink
        }
    }
}

/// A running program: where you are, what of today is done, and what comes next.
struct ProgramRunningCard: View {
    let stored: StoredProgram

    @Environment(AppModel.self) private var app

    var body: some View {
        let today = DayKey(Date())
        let agenda = app.agenda(on: today)
        let items = agenda.counted.filter { $0.program == stored.id }
        let next = agenda.next(in: stored.id, at: ClockTime(Date()).minutes)
        Button { app.open(.program(key: stored.id)) } label: {
            HeraCard {
                HStack(spacing: Space.large) {
                    ProgramDayRing(done: items.count { $0.state == .done }, total: items.count, tint: stored.category.tint, symbol: symbol(today))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(stored.program.title).font(.headline).foregroundStyle(Palette.text)
                        if let active = stored.active { ShortText(active.stateText(today: today)).font(.subheadline).foregroundStyle(Palette.body) }
                        ShortText(note(items, next: next, today: today), spoken: note(items, next: next, today: today, isSpoken: true)).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
                }
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
    }

    private func isPaused(_ today: DayKey) -> Bool { stored.run?.pause(on: today) != nil }
    private func symbol(_ today: DayKey) -> String { isPaused(today) ? "pause.fill" : stored.category.symbol }

    private func note(_ items: [PlannedItem], next: PlannedItem?, today: DayKey, isSpoken: Bool = false) -> String {
        if isPaused(today) { return tr("It goes on where you stopped.", "Es geht weiter, wo du aufgehört hast.") }
        if let start = stored.run?.start, start > today { return stored.program.summary }
        guard !items.isEmpty else { return tr("Nothing planned today", "Heute ist nichts geplant") }
        // What is still open may be voluntary, and the ring counts only what the day asks for.
        guard let next, items.contains(where: { $0.state == .open || $0.state == .partly }) else {
            return tr("All done for today", "Für heute alles erledigt")
        }
        let done = items.count { $0.state == .done }
        if isSpoken { return tr("\(done) of \(items.count) today. Next: \(next.item.title)", "\(done) von \(items.count) heute. Als Nächstes: \(next.item.title)") }
        return HeraFormat.count(done, of: items.count) + tr(" · next: ", " · nächstes: ") + next.item.title
    }
}

/// What of the day is done, as a small ring around the program's symbol.
struct ProgramDayRing: View {
    let done: Int
    let total: Int
    let tint: Color
    let symbol: String
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: 5)
            Circle().trim(from: 0, to: share).stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            Image(systemName: done == total && total > 0 ? "checkmark" : symbol).font(.system(size: size * 0.34, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .animation(.snappy, value: done)
        .accessibilityHidden(true)
    }

    private var share: CGFloat { total == 0 ? 0 : CGFloat(done) / CGFloat(total) }
}
