import SwiftUI
import BinisoftKit
import HeraCore

/// What the last 90 days say: patterns between the journal and the scores, the week, and experiments.
struct InsightsView: View {
    @Environment(AppModel.self) private var app

    @State private var metric: MetricID?
    @State private var direction = InsightBoard.Direction.all
    @State private var isMethodShown = false

    var body: some View {
        let board = app.health.insights.map { InsightBoard($0, factors: app.store.patternFactors) }
        HeraPage(spacing: Space.section) {
            intro.padding(.top, Space.medium)
            if let run = app.health.insights, let board {
                InsightWeekCard(run: run)
                patterns(board)
                InsightAlmostReady(results: board.almostReady)
                InsightUnclear(items: board.unclear)
            } else {
                waiting
            }
            InsightExperiments()
        }
        .navigationTitle(tr("Patterns", "Muster"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(tr("How it works", "So funktioniert es"), systemImage: "info.circle") { isMethodShown = true }
            }
        }
        .sheet(isPresented: $isMethodShown) { InsightMethodSheet() }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Your journal next to your scores", "Dein Journal neben deinen Werten"))
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let run = app.health.insights {
                HStack(spacing: 6) {
                    ShortText(tr("\(run.windowDays) days", "\(run.windowDays) Tage") + " · " + HeraFormat.shortDay(run.today, today: DayKey(Date())),
                              spoken: tr("Last \(run.windowDays) days, as of \(asOf(run.today))", "Letzte \(run.windowDays) Tage, Stand: \(asOf(run.today))"))
                    if app.health.isSearchingPatterns { ProgressView().controlSize(.mini) }
                }
                .font(.subheadline)
                .foregroundStyle(Palette.label)
            }
        }
    }

    /// Inside a sentence "today" and "yesterday" are small. A weekday and a month keep their capital.
    private func asOf(_ day: DayKey) -> String {
        let today = DayKey(Date()), text = HeraFormat.relativeDay(day, today: today)
        return today - day < 2 ? text.lowercased() : text
    }

    // MARK: Nothing yet

    @ViewBuilder private var waiting: some View {
        HeraCard {
            if app.health.isMirror {
                EmptyHint(symbol: "iphone", title: tr("Comes from your iPhone", "Kommt von deinem iPhone"),
                          message: tr("Your iPhone looks for patterns and sends them here when both are in the same Wi-Fi.",
                                      "Dein iPhone sucht nach Mustern und schickt sie hierher, wenn beide im selben WLAN sind."),
                          hera: .explaining)
            } else if app.health.phase == .starting || app.health.isSearchingPatterns || app.health.isCalculating {
                VStack(spacing: Space.medium) {
                    BuddyFigure(mood: .thinking, size: 96).buddyStandsHere()
                    Text(tr("Hera is comparing your days", "Hera vergleicht deine Tage")).font(.headline).foregroundStyle(Palette.text).multilineTextAlignment(.center)
                    ProgressView()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.large)
            } else if !app.health.hasBeenAsked {
                EmptyHint(symbol: "heart.text.square", title: tr("Hera needs your measurements", "Hera braucht deine Messwerte"),
                          message: tr("Patterns compare your answers with sleep, recovery and stress from Apple Health.",
                                      "Muster vergleichen deine Antworten mit Schlaf, Erholung und Stress aus Apple Health."),
                          actionTitle: tr("Allow Apple Health", "Apple Health erlauben"), action: { app.open(.welcome) }, hera: .explaining)
            } else {
                EmptyHint(symbol: "point.3.connected.trianglepath.dotted", title: tr("No patterns yet", "Noch keine Muster"),
                          message: tr("Answer a few questions every day. After about three weeks the first comparisons are possible.",
                                      "Beantworte jeden Tag ein paar Fragen. Nach etwa drei Wochen sind erste Vergleiche möglich."),
                          actionTitle: tr("Open journal", "Journal öffnen"), action: { app.show(.journal) }, hera: .encouraging)
            }
        }
    }

    // MARK: Patterns

    @ViewBuilder private func patterns(_ board: InsightBoard) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What stands out", "Was auffällt"), detail: tr("Links, not causes. Tap a card for the numbers.", "Zusammenhänge, keine Ursachen. Tippe auf eine Karte für die Zahlen."))
            if board.cards.isEmpty {
                HeraCard {
                    EmptyHint(symbol: "sparkles", title: tr("Nothing clear yet", "Noch nichts Klares"),
                              message: tr("That is normal. Hera only shows what holds up against chance.",
                                          "Das ist normal. Hera zeigt nur, was dem Zufall standhält."))
                }
            } else {
                filters(board)
                let shown = board.cards(metric: metric, direction: direction)
                if shown.isEmpty {
                    Text(tr("Nothing for this choice.", "Zu dieser Auswahl gibt es nichts."))
                        .font(.subheadline)
                        .foregroundStyle(Palette.label)
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
                ForEach(shown) { card in InsightFindingCard(card: card) }
            }
        }
        .animation(.snappy, value: metric)
        .animation(.snappy, value: direction)
    }

    private func filters(_ board: InsightBoard) -> some View {
        VStack(spacing: Space.small) {
            if board.metrics.count > 1 {
                // The chips have their own margin and reach to the edge of the page.
                ChipRow(items: [MetricID?.none] + board.metrics.map { MetricID?.some($0) }, selection: $metric,
                        title: { $0?.title ?? tr("All", "Alle") }, symbol: { $0?.symbol })
                    .scrollClipDisabled()
                    .padding(.horizontal, -Space.large)
            }
            Picker(tr("Direction", "Richtung"), selection: $direction) {
                ForEach(InsightBoard.Direction.allCases) { direction in Text(direction.title).tag(direction) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        // A filter for something that is gone would show an empty page.
        .onChange(of: board.metrics) { _, known in if let chosen = metric, !known.contains(chosen) { metric = nil } }
    }
}

/// How the comparisons are made, in plain words.
private struct InsightMethodSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HeraPage(spacing: Space.medium) {
                ForEach(InsightMethod.sections) { section in
                    HeraCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(section.title).font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                            Text(section.text).font(.subheadline).foregroundStyle(Palette.body)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, Space.small)
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle(tr("How it works", "So funktioniert es"))
            .inlineNavigationTitle()
            .sheetTitleColour()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Schließen"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 600, minHeight: 520, idealHeight: 680)
        .sheetEdgeColour()
        #endif
    }
}
