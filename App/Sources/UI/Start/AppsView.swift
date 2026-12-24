import SwiftUI
import BinisoftKit
import HeraCore

/// The exchange with George, Serena, Nina, Finn, Theo, Maria and Thalia: who is connected, what arrives and what went wrong.
struct AppsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var isChecking = false
    @State private var checks = 0
    #if os(iOS)
    @State private var sharesDays = WidgetBridge.sharesDays
    #endif

    var body: some View {
        let board = app.appsBoard
        return HeraPage(spacing: Space.section, topOnMac: Space.medium) {
            summary(board)
            if app.health.isMirror { mirrorNote } else if !app.health.isDemo, AppsState.folder == nil { folderNote }
            if board.problemCount > 0 { AppsProblems(board: board) }
            list(board)
            #if os(iOS)
            if hasReader, !app.health.isDemo { sharing }
            #endif
            privacy
            tools(board)
        }
        .navigationTitle(tr("Binisoft apps", "Binisoft-Apps"))
        .inlineNavigationTitle()
        .toolbar {
            if canCheck {
                ToolbarItem(placement: .primaryAction) {
                    Button(tr("Check now", "Jetzt prüfen"), systemImage: "arrow.clockwise", action: check).disabled(isChecking)
                }
            }
        }
        .refreshable { if canCheck { await scan() } }
        .task { if canCheck { await scan() } }
        .onChange(of: scenePhase) { _, phase in if phase == .active, canCheck { check() } }
        .sensoryFeedback(.success, trigger: checks)
    }

    private var canCheck: Bool { !app.health.isMirror && !app.health.isDemo && AppsState.folder != nil }

    private func check() {
        Task { await scan() }
    }

    private func scan() async {
        guard !isChecking else { return }
        withAnimation(.snappy) { isChecking = true }
        await app.health.scanApps()
        withAnimation(.snappy) { isChecking = false }
    }

    // MARK: At the top

    private func summary(_ board: AppsBoard) -> some View {
        HeraCard {
            BuddyCard(mood: isChecking ? .thinking : board.problemCount > 0 ? .uncertain : .idle, title: headline(board),
                      text: tr("Each one tells me more about your days. You need none of them.",
                               "Jede erzählt mir mehr über deine Tage. Du brauchst keine davon."),
                      source: lastLook) {
                if canCheck {
                    Button {
                        check()
                        checks += 1
                    } label: {
                        HStack(spacing: Space.small) {
                            if isChecking { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                            Text(isChecking ? tr("Looking", "Ich schaue nach") : tr("Check now", "Jetzt prüfen"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.hera).controlSize(.large)
                    .disabled(isChecking)
                }
            }
        }
    }

    private func headline(_ board: AppsBoard) -> String {
        switch board.connectedCount {
        case 0: tr("No app connected yet", "Noch keine App verbunden")
        case 1: tr("1 of \(board.rows.count) apps connected", "1 von \(board.rows.count) Apps verbunden")
        default: tr("\(board.connectedCount) of \(board.rows.count) apps connected", "\(board.connectedCount) von \(board.rows.count) Apps verbunden")
        }
    }

    private var lastLook: String {
        if app.health.isDemo { return tr("Made-up data in the demo", "Erfundene Daten in der Demo") }
        if app.health.isMirror { return tr("Your iPhone reads them", "Dein iPhone liest sie") }
        guard let last = app.health.apps.lastScan else { return tr("Not looked yet", "Noch nicht nachgesehen") }
        return tr("Last look: \(last.startText)", "Zuletzt nachgesehen: \(last.startText)")
    }

    private var mirrorNote: some View {
        note("laptopcomputer.and.iphone", tr("On the Mac you see the result", "Am Mac siehst du das Ergebnis"),
             tr("Hera on your iPhone reads the other apps and sends the finished numbers here. Open this page on the iPhone to see each app's state.",
                "Hera auf deinem iPhone liest die anderen Apps und schickt die fertigen Zahlen hierher. Den Stand jeder App siehst du auf dieser Seite am iPhone."))
    }

    private var folderNote: some View {
        note("folder.badge.questionmark", tr("The shared folder isn't there", "Der gemeinsame Ordner fehlt"),
             tr("Hera and the other apps meet in a folder on this device. It is only there when all of them come from the same place, for example all from TestFlight. Update them there and open this page again.",
                "Hera und die anderen Apps treffen sich in einem Ordner auf diesem Gerät. Den gibt es nur, wenn alle aus derselben Quelle stammen, zum Beispiel alle aus TestFlight. Aktualisiere sie dort und öffne diese Seite noch einmal."))
    }

    private func note(_ symbol: String, _ title: String, _ text: String) -> some View {
        StartCard { StartRow(symbol: symbol, tint: Palette.info, title: title, detail: text, trailing: nil) }
    }

    // MARK: The apps

    private func list(_ board: AppsBoard) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Apps", "Apps"))
            StartList(items: board.rows, inset: Space.large + AppRow.badge + Space.medium) { row in
                NavigationLink { AppDetailPage(sibling: row.app) } label: { AppRow(row: row, showsStatus: !app.health.isMirror) }.buttonStyle(.plain)
            }
        }
    }

    /// George and Nina are the two that can use Hera's day scores.
    private var hasReader: Bool { SiblingApps.knows(.george) || SiblingApps.knows(.nina) }

    #if os(iOS)
    private var sharing: some View {
        StartCard {
            Toggle(isOn: $sharesDays) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Give my day scores to George and Nina", "Meine Tageswerte an George und Nina geben")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(tr("Recovery, sleep, strain and the like from the last 14 days, so they can plan around them. Only on this device, and never your Health Score.",
                            "Erholung, Schlaf, Belastung und Ähnliches aus den letzten 14 Tagen, damit sie danach planen können. Nur auf diesem Gerät, und nie dein Health Score."))
                        .font(.footnote).foregroundStyle(Palette.label)
                }
            }
            .tint(Palette.accent)
            .padding(.vertical, Space.small)
            .onChange(of: sharesDays) { _, shares in
                WidgetBridge.sharesDays = shares
                if shares { app.refreshMoment() }
            }
        }
    }
    #endif

    private var privacy: some View {
        StartCard {
            StartRow(symbol: "lock.fill", tint: Palette.label, title: tr("It stays on this device", "Es bleibt auf diesem Gerät"),
                     detail: hasReader
                         ? tr("Every app puts small files into a shared folder, and Hera only reads them. She puts there what her widgets show and, if you like, your day scores for George and Nina.",
                              "Jede App legt kleine Dateien in einen gemeinsamen Ordner, und Hera liest sie nur. Sie selbst legt dort ab, was ihre Widgets zeigen, und, wenn du magst, deine Tageswerte für George und Nina.")
                         : tr("Every app puts small files into a shared folder, and Hera only reads them. She puts there what her widgets show: today's scores and your plan.",
                              "Jede App legt kleine Dateien in einen gemeinsamen Ordner, und Hera liest sie nur. Sie selbst legt dort ab, was ihre Widgets zeigen: deine Scores von heute und deinen Plan."),
                     trailing: nil)
        }
    }

    private func tools(_ board: AppsBoard) -> some View {
        VStack(spacing: Space.medium) {
            VStack(spacing: Space.small) {
                StartCopyButton(title: tr("Copy report", "Bericht kopieren")) {
                    board.report(version: AppVersion.main.display, lastScan: app.health.apps.lastScan, hasFolder: AppsState.folder != nil)
                }
                Text(tr("For support, without health values.", "Für den Support, ohne Gesundheitswerte."))
                    .font(.footnote).foregroundStyle(Palette.label).multilineTextAlignment(.center)
            }
            StartCard {
                NavigationLink { LogView(appName: AppInfo.name, mode: app.mode) } label: {
                    StartRow(symbol: "list.bullet.rectangle", tint: Palette.label, title: tr("Log", "Protokoll"), detail: tr("What Hera did and when, without health values", "Was Hera wann getan hat, ohne Gesundheitswerte"))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

extension AppModel {
    /// The state of every app. The demo shows what its made-up person uses.
    var appsBoard: AppsBoard {
        guard health.isDemo else {
            // An app that only hands over its score is connected as well.
            let inbox = SisterInbox.shared, wrote = inbox.looks.compactMapValues(\.writtenAt)
            let sources = health.apps.sources.merging(wrote.map { ($0.key.rawValue, $0.value) }) { max($0, $1) }
            return AppsBoard(sources: sources, problems: health.apps.problems + inbox.problems, serena: health.apps.serena)
        }
        var sources: [String: Date] = [:]
        for file in DemoWorld.shared.files {
            guard let date = file.generatedDate else { continue }
            let source = file.source.lowercased()
            sources[source] = max(sources[source] ?? date, date)
        }
        if let last = DemoWorld.shared.health.strength.map(\.end).max() { sources[SiblingApp.george.rawValue] = last }
        for app in SisterScoreFile.supportedApps {
            if let date = DemoWorld.shared.look(app)?.writtenAt { sources[app.rawValue] = max(sources[app.rawValue] ?? date, date) }
        }
        return AppsBoard(sources: sources, problems: [])
    }
}

private struct AppRow: View {
    static let badge: CGFloat = 40

    let row: AppsBoard.Row
    let showsStatus: Bool

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: row.app.symbol, tint: row.app.tint, size: Self.badge)
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.small) { name; pill }
                    VStack(alignment: .leading, spacing: 4) { name; pill }
                }
                Text(row.app.gives.text).font(.footnote).foregroundStyle(Palette.label)
                if showsStatus, let last = row.lastWrote {
                    Text("\(StatSign.last.inline) \(last.startText)").font(.caption).monospacedDigit().foregroundStyle(Palette.label)
                        .accessibilityLabel(tr("Last: \(last.startText)", "Zuletzt: \(last.startText)"))
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.axis).accessibilityHidden(true)
        }
        .padding(.vertical, Space.medium)
        .frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var name: some View { Text(row.app.name).font(.body.weight(.semibold)).foregroundStyle(Palette.text) }

    @ViewBuilder private var pill: some View {
        if showsStatus { AppStatusPill(row: row) }
    }
}

struct AppStatusPill: View {
    let row: AppsBoard.Row

    var body: some View {
        if !row.problems.isEmpty {
            Pill(text: tr("Please look", "Bitte ansehen"), symbol: "exclamationmark.circle", tint: Palette.worse)
        } else {
            Pill(text: row.status.title, symbol: row.status.symbol, tint: row.status == .active ? Palette.better : Palette.label)
        }
    }
}

extension SiblingApp {
    var tint: Color {
        switch self {
        case .george: ScoreKind.strain.ink
        case .nina: ScoreKind.nutrition.ink
        case .serena: ScoreKind.sleep.ink
        case .maria: ScoreKind.stress.ink
        case .theo: Palette.info
        case .finn: ScoreKind.energy.ink
        case .thalia: ScoreKind.recovery.ink
        }
    }
}
