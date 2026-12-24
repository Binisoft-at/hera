import SwiftUI
import HeraCore

/// "What the numbers mean": every score, every metric and every word, in plain language and searchable.
struct GuideView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HeraPage(spacing: Space.section, topOnMac: Space.medium) {
            if isSearching { GuideResults(query: query) } else { contents }
        }
        .modifier(GuideSearchField(text: $query, prompt: tr("Search: HRV, zone 2, Oura …", "Suchen: HRV, Zone 2, Oura …")))
        #if os(iOS)
        .textInputAutocapitalization(.never)
        #endif
        .autocorrectionDisabled()
        .navigationTitle(tr("What the numbers mean", "Was die Zahlen bedeuten"))
        .inlineNavigationTitle()
    }

    private var contents: some View {
        Group {
            welcome
            group(tr("Scores", "Scores"), tr("Made of several values. You can see every step.", "Aus mehreren Werten berechnet. Du siehst jeden Schritt."), GuideIndex.scores)
            group(tr("Good to understand", "Gut zu verstehen"), nil, GuideIndex.basics)
            group(tr("Metrics", "Messwerte"), tr("What each one is, why it matters and what moves it.", "Was sie sind, warum sie zählen und was sie bewegt."), GuideIndex.groups)
            group(tr("Hera and your data", "Hera und deine Daten"), nil, GuideIndex.more)
        }
    }

    private var welcome: some View {
        HeraCard {
            BuddyCard(mood: .explaining, title: tr("No secret numbers", "Keine geheimen Zahlen"),
                      text: tr("Look up how each one is made, or simply ask me.", "Schau nach, wie jede entsteht, oder frag mich einfach."))
        }
    }

    private func group(_ title: String, _ detail: String?, _ rows: [GuideRow]) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(title, detail: detail)
            GuideList(rows: rows)
        }
    }
}

/// Always visible on the iPhone. Otherwise it only shows after pulling the page down, and nobody knows that these long lists can be searched.
struct GuideSearchField: ViewModifier {
    @Binding var text: String
    let prompt: String

    func body(content: Content) -> some View {
        #if os(iOS)
        content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        #else
        content.searchable(text: $text, prompt: prompt)
        #endif
    }
}

/// Lines that open their page.
struct GuideList: View {
    let rows: [GuideRow]

    var body: some View {
        StartList(items: rows) { row in
            NavigationLink { GuideTopicPage(topic: row.topic) } label: {
                StartRow(symbol: row.symbol, tint: row.topic.tint, title: row.title, detail: row.preview, lines: 3)
            }
            .buttonStyle(.plain)
        }
    }
}

extension GuideTopic {
    var tint: Color {
        switch self {
        case .score(let metric), .metric(let metric): metric.tint
        case .group(let group): group.tint
        case .zones: ScoreKind.strain.ink
        case .healthReading, .bloodTest: ScoreKind.recovery.ink
        case .setup, .setupPart: Palette.info
        case .word, .statusWords, .signs, .glossary, .otherApps, .sources, .dataPlaces: Palette.info
        }
    }
}

/// What the search finds, best kind first. Nothing found: Hera can still be asked.
private struct GuideResults: View {
    let query: String
    @Environment(AppModel.self) private var app
    @State private var finds: [GuideFinds] = []
    @State private var searched = ""

    var body: some View {
        Group {
            ForEach(finds) { find in
                VStack(alignment: .leading, spacing: Space.medium) {
                    SectionTitle(find.kind.title)
                    GuideList(rows: find.rows)
                }
            }
            if finds.isEmpty, !searched.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: tr("Nothing found", "Nichts gefunden"),
                          message: tr("Try a shorter word, or ask me in your own words.", "Versuch es mit einem kürzeren Wort oder frag mich in deinen Worten."))
            }
            if !searched.isEmpty { ask }
        }
        .task(id: query) {
            // A short wait keeps typing smooth; the search looks through every text of the guide.
            if !searched.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }
            guard !Task.isCancelled else { return }
            let text = query
            let found = await Task.detached(priority: .userInitiated) { GuideIndex.finds(for: text) }.value
            guard !Task.isCancelled else { return }
            finds = found
            searched = text
        }
    }

    private var ask: some View {
        StartCard {
            Button { app.open(.buddy(question: searched)) } label: {
                StartRow(symbol: "bubble.left.fill", title: tr("Ask Hera", "Hera fragen"), detail: tr("“\(searched)”", "„\(searched)“"))
            }
            .buttonStyle(.plain)
        }
    }
}
