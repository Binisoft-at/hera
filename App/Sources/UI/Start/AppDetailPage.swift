import SwiftUI
import BinisoftKit
import HeraCore

/// One Binisoft app: its state, what Hera takes from it and why, what to switch on, and what couldn't be read.
struct AppDetailPage: View {
    let sibling: SiblingApp
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var isMissing = false

    private var guide: SetupSection? { SetupGuide.allApps.first { $0.id == sibling.rawValue } }

    var body: some View {
        let row = app.appsBoard.rows.first { $0.app == sibling }
        return HeraPage(spacing: Space.section) {
            if let row {
                header(row)
                if !row.problems.isEmpty { AppsProblemList(problems: row.problems) }
            }
            if let guide { use(guide) }
            if sibling == .george { log }
            if SisterScoreFile.supportedApps.contains(sibling), !app.health.isMirror { score }
            if sibling == .serena, let row, !app.health.isMirror, !app.health.isDemo { nights(row) }
            if let guide { GuideTips(title: tr("Switch this on there", "Das schaltest du dort ein"), tips: guide.steps, tint: sibling.tint, isNumbered: true) }
            if !sibling.metrics.isEmpty { values }
        }
        .navigationTitle(sibling.name)
        .inlineNavigationTitle()
        .alert(tr("\(sibling.name) didn't open", "\(sibling.name) ging nicht auf"), isPresented: $isMissing) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(tr("The app may not be on this device yet.", "Vielleicht ist die App noch nicht auf diesem Gerät."))
        }
    }

    // MARK: State

    private func header(_ row: AppsBoard.Row) -> some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.large) {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: sibling.symbol, tint: sibling.tint, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        if !app.health.isMirror { AppStatusPill(row: row) }
                        Text(state(row)).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                if let url = sibling.url {
                    Button {
                        openURL(url) { isOpen in if !isOpen { isMissing = true } }
                    } label: { Label(tr("Open \(sibling.name)", "\(sibling.name) öffnen"), systemImage: "arrow.up.forward.app").frame(maxWidth: .infinity) }
                        .buttonStyle(.heraMain).controlSize(.large)
                }
            }
        }
    }

    private func state(_ row: AppsBoard.Row) -> String {
        if app.health.isMirror { return tr("Your iPhone reads this app and sends the finished numbers to your Mac.", "Dein iPhone liest diese App und schickt die fertigen Zahlen an deinen Mac.") }
        guard let last = row.lastWrote else {
            return tr("\(sibling.name) hasn't left anything for Hera on this device. The steps below help.", "\(sibling.name) hat auf diesem Gerät noch nichts für Hera hinterlegt. Die Schritte unten helfen.")
        }
        switch row.status {
        case .quiet: return tr("Last wrote \(last.startText). Open the app once and it writes again.", "Hat zuletzt geschrieben: \(last.startText). Öffne die App einmal, dann schreibt sie wieder.")
        case .active, .neverSeen: return tr("Last wrote \(last.startText)", "Hat zuletzt geschrieben: \(last.startText)")
        }
    }

    // MARK: What for

    private func use(_ guide: SetupSection) -> some View {
        GuideText(parts: [(tr("What Hera takes", "Was Hera nimmt"), sibling.gives.text + "."), (tr("What it is for", "Wofür"), guide.gain.text)])
    }

    /// George keeps years of training that aren't in the shared folder.
    private var log: some View {
        StartCard {
            Button { app.open(.importData(.choose)) } label: {
                StartRow(symbol: "square.and.arrow.down", tint: sibling.tint, title: tr("Bring all your workouts", "Alle Trainings holen"),
                         detail: app.store.strength.isEmpty ? tr("Export it in George as CSV, then import it here", "In George als CSV exportieren, dann hier importieren")
                             : tr("\(app.store.strength.count) sessions are here already", "\(app.store.strength.count) Trainings sind schon da"))
            }
            .buttonStyle(.plain)
        }
    }

    /// Whether her numbers count, because Hera can also calculate nights without her.
    private func nights(_ row: AppsBoard.Row) -> some View {
        StartCard {
            StartRow(symbol: "moon.zzz.fill", tint: sibling.tint, title: tr("Your nights", "Deine Nächte"),
                     detail: row.sleepWrote.map { tr("The numbers come from Serena, as of \($0.startText)", "Die Zahlen kommen von Serena, Stand: \($0.startText)") }
                         ?? tr("No numbers from Serena yet. Until then Hera calculates your nights herself.", "Von Serena sind noch keine Zahlen da. Bis dahin berechnet Hera deine Nächte selbst."), trailing: nil)
        }
    }

    /// The number this app hands over, because Hera has one of her own until it arrives.
    private var score: some View {
        let look = app.health.isDemo ? DemoWorld.shared.look(sibling) : SisterInbox.shared.looks[sibling], today = DayKey(Date())
        let newest = (look?.newest ?? []).filter { $0.kind != .fitness || look?.fitness == nil }
        return StartCard {
            VStack(spacing: 0) {
                if let fitness = look?.fitness {
                    StartRow(symbol: StandingPartID.fitness.symbol, tint: sibling.tint, title: "Fitness Score \(fitness.score)",
                             detail: [fitness.band, fitness.changeText, HeraFormat.relativeDay(fitness.day, today: today)].compactMap { $0 }.joined(separator: " · "), trailing: nil)
                }
                ForEach(newest, id: \.kind) { score in
                    if score.kind != newest.first?.kind { Hairline().padding(.leading, 48) }
                    StartRow(symbol: score.kind.part.symbol, tint: sibling.tint, title: "\(name(of: score.kind)) \(Int(score.value.rounded()))",
                             detail: HeraFormat.relativeDay(score.day, today: today), trailing: nil)
                }
                if newest.isEmpty, look?.fitness == nil {
                    StartRow(symbol: MetricID.healthScore.symbol, tint: sibling.tint, title: tr("Score for Hera", "Wert für Hera"),
                             detail: tr("Nothing from \(sibling.name) yet. Until then Hera works it out herself.", "Von \(sibling.name) ist noch keiner da. Bis dahin rechnet Hera selbst."), trailing: nil)
                }
            }
        }
    }

    private func name(of kind: SisterScoreKind) -> String {
        switch kind {
        case .mind: MetricID.mindScore.title
        case .soul: MetricID.soulScore.title
        case .fitness: "Fitness"
        case .nutrition: MetricID.nutrition.title
        }
    }

    private var values: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("In Hera", "In Hera"), detail: tr("Numbers that come from here or get better with it", "Zahlen, die von hier kommen oder damit besser werden"))
            HeraCard {
                VStack(spacing: 0) {
                    ForEach(sibling.metrics) { metric in
                        if metric != sibling.metrics.first { Hairline() }
                        MetricRow(metric: metric)
                    }
                }
            }
        }
    }
}

// MARK: - Problems

/// Everything the last look couldn't read, grouped by app.
struct AppsProblems: View {
    let board: AppsBoard

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Couldn't be read", "Ließ sich nicht lesen"), detail: tr("Everything else arrived. Hera tries these files again every time.", "Alles andere ist angekommen. Hera versucht es bei diesen Dateien jedes Mal wieder."))
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(board.rows.filter { !$0.problems.isEmpty }) { row in
                        NavigationLink { AppDetailPage(sibling: row.app) } label: {
                            StartRow(symbol: row.app.symbol, tint: Palette.worse, title: row.app.name, detail: summary(row.problems)).padding(.horizontal, Space.large)
                        }
                        .buttonStyle(.plain)
                    }
                    if !board.otherProblems.isEmpty {
                        StartRow(symbol: "questionmark.folder", tint: Palette.label, title: tr("Another app", "Eine andere App"), detail: summary(board.otherProblems), trailing: nil)
                            .padding(.horizontal, Space.large)
                    }
                }
                .padding(.vertical, Space.small)
            }
        }
    }

    private func summary(_ problems: [ExchangeScan.Problem]) -> String {
        let first = problems.first.map { $0.place + ": " + $0.reason } ?? ""
        return problems.count < 2 ? first : first + tr(", and \(problems.count - 1) more", ", und \(problems.count - 1) weitere")
    }
}

/// The single files of one app. The file name is there for a support message.
struct AppsProblemList: View {
    let problems: [ExchangeScan.Problem]
    @State private var showsAll = false
    private static let shown = 5

    var body: some View {
        let visible = showsAll ? problems : Array(problems.prefix(Self.shown))
        return VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Couldn't be read", "Ließ sich nicht lesen"), detail: tr("Update the app and open it once. If it stays, copy the report for support.", "Aktualisiere die App und öffne sie einmal. Bleibt es dabei, kopier den Bericht für den Support."))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ForEach(visible, id: \.self) { problem in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(problem.place).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                            Text(problem.reason).font(.subheadline).foregroundStyle(Palette.body)
                            Text(verbatim: problem.file).font(.caption.monospaced()).foregroundStyle(Palette.label)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityElement(children: .combine)
                    }
                    if problems.count > Self.shown {
                        Button(showsAll ? tr("Show less", "Weniger zeigen") : tr("Show all \(problems.count)", "Alle \(problems.count) zeigen")) { withAnimation(.snappy) { showsAll.toggle() } }
                            .font(.subheadline.weight(.medium)).buttonStyle(.plain).foregroundStyle(Palette.accent).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                }
            }
        }
    }
}
