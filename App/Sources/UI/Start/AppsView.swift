import SwiftUI
import BinisoftKit
import HeraCore

/// The exchange with George, Serena, Nina, Finn, Theo, Maria and Thalia: who is connected, what arrives and what went wrong.
struct AppsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var isChecking = false
    @State private var checks = 0

    var body: some View {
        let board = app.appsBoard
        return HeraPage(spacing: Space.section) {
            summary(board)
            if app.health.isMirror { mirrorNote } else if !app.health.isDemo, AppsState.folder == nil { folderNote }
            if board.problemCount > 0 { AppsProblems(board: board) }
            list(board)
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
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    BuddyFace(mood: isChecking ? .thinking : .idle, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline(board)).font(.headline).foregroundStyle(Palette.text).contentTransition(.numericText())
                        Text(lastLook).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                StartText(tr("The more of them you use, the better Hera understands your days. You need none of them.",
                             "Je mehr du davon benutzt, desto besser versteht Hera deine Tage. Du brauchst aber keine davon."))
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
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).tint(Palette.accent)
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
        HeraCard { StartRow(symbol: symbol, tint: Palette.info, title: title, detail: text, trailing: nil) }
    }

    // MARK: The apps

    private func list(_ board: AppsBoard) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Apps", "Apps"))
            StartList(items: board.rows) { row in
                NavigationLink { AppDetailPage(sibling: row.app) } label: { AppRow(row: row, showsStatus: !app.health.isMirror) }.buttonStyle(.plain)
            }
        }
    }

    private var privacy: some View {
        HeraCard {
            StartRow(symbol: "lock.fill", tint: Palette.label, title: tr("It stays on this device", "Es bleibt auf diesem Gerät"),
                     detail: tr("Every app writes its own small files into the shared folder, and Hera only reads them. Her own share is what her widgets show: today's scores and your plan.",
                                "Jede App schreibt ihre eigenen kleinen Dateien in den gemeinsamen Ordner, und Hera liest sie nur. Von ihr liegt dort, was ihre Widgets zeigen: deine Scores von heute und dein Plan."), trailing: nil)
        }
    }

    private func tools(_ board: AppsBoard) -> some View {
        VStack(spacing: Space.medium) {
            VStack(spacing: Space.small) {
                StartCopyButton(title: tr("Copy report", "Bericht kopieren")) {
                    board.report(version: AppVersion.main.display, lastScan: app.health.apps.lastScan, hasFolder: AppsState.folder != nil)
                }
                Text(tr("For support: which app wrote when, without health values.", "Für den Support: welche App wann geschrieben hat, ohne Gesundheitswerte."))
                    .font(.footnote).foregroundStyle(Palette.label).multilineTextAlignment(.center)
            }
            HeraCard {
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
        guard health.isDemo else { return AppsBoard(sources: health.apps.sources, problems: health.apps.problems) }
        var sources: [String: Date] = [:]
        for file in DemoWorld.shared.files {
            guard let date = file.generatedDate else { continue }
            let source = file.source.lowercased()
            sources[source] = max(sources[source] ?? date, date)
        }
        if let last = DemoWorld.shared.health.strength.map(\.end).max() { sources[SiblingApp.george.rawValue] = last }
        return AppsBoard(sources: sources, problems: [])
    }
}

private struct AppRow: View {
    let row: AppsBoard.Row
    let showsStatus: Bool

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: row.app.symbol, tint: row.app.tint, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.small) { name; pill }
                    VStack(alignment: .leading, spacing: 3) { name; pill }
                }
                Text(row.app.gives.text).font(.footnote).foregroundStyle(Palette.label)
                if showsStatus, let last = row.lastWrote {
                    Text(tr("Last: \(last.startText)", "Zuletzt: \(last.startText)")).font(.caption).monospacedDigit().foregroundStyle(Palette.label)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.axis).accessibilityHidden(true)
        }
        .padding(.vertical, 10)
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
        case .thalia: Palette.accent
        }
    }
}
