import SwiftUI
import BinisoftKit
import HeraCore

/// "Import my data": a file, a pasted text, or something another AI makes for Hera. Everything is shown before it is saved.
struct ImportView: View {
    let start: ImportStart

    var body: some View {
        if case .prompt(let name) = start, let prompt = HeraPrompt(rawValue: name) {
            ImportPromptPage(kind: .plan(prompt))
        } else {
            ImportChoosePage(start: start)
        }
    }
}

struct ImportChoosePage: View {
    let start: ImportStart
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var reader = ImportReader()
    @State private var hasStarted = false

    var body: some View {
        HeraPage(spacing: Space.section) {
            StartText(tr("Hera reads tables, text and the answers of other AIs. You see everything first and choose what stays.",
                         "Hera liest Tabellen, Texte und die Antworten anderer KIs. Du siehst alles zuerst und entscheidest, was bleibt."))
            sources
            prompts
            george
            more
        }
        .navigationTitle(tr("Import my data", "Meine Daten importieren"))
        .inlineNavigationTitle()
        .importFlow(reader)
        .onAppear(perform: begin)
        .onDisappear { if app.sheet == nil { ImportDrop.cleanUp() } }
    }

    /// Opened with a file from Files, Mail or the share menu: read it at once.
    private func begin() {
        guard !hasStarted else { return }
        hasStarted = true
        switch start {
        case .file(let url): reader.read(url, store: app.store)
        case .text(let text): reader.read(text, store: app.store)
        case .choose, .prompt: break
        }
    }

    private var sources: some View {
        HeraCard(padding: 0) {
            VStack(spacing: 0) {
                Button { reader.isChoosingFile = true } label: {
                    StartRow(symbol: "folder.fill", title: tr("Open a file", "Datei öffnen"),
                             detail: PlatformInfo.isMac ? tr("CSV, text, PDF or photo. Or drop it here.", "CSV, Text, PDF oder Foto. Oder zieh sie hierher.")
                                 : tr("CSV, text, PDF or photo", "CSV, Text, PDF oder Foto"))
                }
                Hairline().padding(.leading, 64)
                NavigationLink { ImportPastePage() } label: {
                    StartRow(symbol: "doc.on.clipboard.fill", tint: Palette.info, title: tr("Paste text", "Text einfügen"),
                             detail: tr("The whole answer of another AI, or a table", "Die ganze Antwort einer anderen KI oder eine Tabelle"))
                }
                Hairline().padding(.leading, 64)
                NavigationLink(value: AppPlace.labScan) {
                    StartRow(symbol: "testtube.2", tint: ScoreKind.stress.ink, title: tr("Read a report", "Befund einlesen"),
                             detail: tr("Photograph lab results or open the PDF", "Laborbefund fotografieren oder als PDF öffnen"))
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.small)
        }
    }

    private var prompts: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Let another AI make it", "Von einer anderen KI erstellen lassen"),
                         detail: tr("ChatGPT, Claude, Gemini or any other. You copy a text there and bring the answer back.",
                                    "ChatGPT, Claude, Gemini oder eine andere. Du kopierst dort einen Text hinein und holst die Antwort zurück."))
            LazyVGrid(columns: columns, alignment: .leading, spacing: Space.medium) {
                ForEach(ImportPromptKind.all) { kind in
                    NavigationLink { ImportPromptPage(kind: kind) } label: { ImportPromptCard(kind: kind) }.pressable()
                }
            }
        }
    }

    private var columns: [GridItem] {
        let width: CGFloat = textSize.isAccessibilitySize ? 280 : 156
        return [GridItem(.adaptive(minimum: width), spacing: Space.medium, alignment: .top)]
    }

    private var george: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Your training log from George", "Dein Trainingslog aus George"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    StartText(tr("Every set with weight and repetitions, for muscle load and strength.", "Jeder Satz mit Gewicht und Wiederholungen, für Muskelbelastung und Kraft."))
                    StartStep(number: 1, title: tr("Export it in George", "In George exportieren"),
                              text: tr("Settings, Import & Export, Export Workout Log (CSV)", "Einstellungen, Import & Export, „Export Workout Log (CSV)“"))
                    StartStep(number: 2, title: tr("Open the file here", "Datei hier öffnen"),
                              text: tr("You can do it again at any time. Hera only adds what is new.", "Das geht jederzeit wieder. Hera ergänzt nur, was neu ist."))
                    Button { reader.isChoosingFile = true } label: { Label(tr("Open a file", "Datei öffnen"), systemImage: "folder").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).tint(Palette.accent)
                }
            }
        }
    }

    private var more: some View {
        HeraCard(padding: 0) {
            VStack(spacing: 0) {
                NavigationLink { ImportExamplePage() } label: {
                    StartRow(symbol: "doc.text.magnifyingglass", tint: Palette.label, title: tr("Example file", "Beispieldatei"),
                             detail: tr("See what a Hera file looks like and try the import", "Sieh dir eine Hera-Datei an und probier den Import aus"))
                }
                Hairline().padding(.leading, 64)
                NavigationLink { ImportExportPage() } label: {
                    StartRow(symbol: "square.and.arrow.up", tint: Palette.label, title: tr("Take my data with me", "Meine Daten mitnehmen"),
                             detail: tr("Everything you entered as a file, or only one part", "Alles, was du eingetragen hast, als Datei oder nur ein Teil davon"))
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.small)
        }
    }
}

/// What another AI can make for Hera.
enum ImportPromptKind: Hashable, Identifiable {
    case plan(HeraPrompt)
    /// Lab reports as a table.
    case labs

    static var all: [ImportPromptKind] { HeraPrompt.allCases.map(ImportPromptKind.plan) + [.labs] }

    var id: String { switch self { case .plan(let prompt): prompt.id; case .labs: "labs" } }

    var title: String {
        switch self {
        case .plan(let prompt): prompt.title
        case .labs: tr("Lab reports", "Laborbefunde")
        }
    }

    var summary: String {
        switch self {
        case .plan(let prompt): prompt.summary
        case .labs: tr("Years of reports become one table that Hera reads.", "Aus jahrelangen Befunden wird eine Tabelle, die Hera liest.")
        }
    }

    var symbol: String { switch self { case .plan(let prompt): prompt.symbol; case .labs: "testtube.2" } }

    var tint: Color {
        switch self {
        case .plan(.full): Palette.accent
        case .plan(.training): MetricGroup.activity.tint
        case .plan(.sleep): MetricGroup.sleep.tint
        case .plan(.supplements): MetricGroup.food.tint
        case .plan(.audio): MetricGroup.mind.tint
        case .plan(.habits): Palette.better
        case .labs: ScoreKind.stress.ink
        }
    }
}

struct ImportPromptCard: View {
    let kind: ImportPromptKind

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SymbolBadge(symbol: kind.symbol, tint: kind.tint, size: 36)
            Text(kind.title).font(.headline).foregroundStyle(Palette.text)
            Text(kind.summary).font(.footnote).foregroundStyle(Palette.label)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .padding(Space.large)
        .frame(maxWidth: .infinity, minHeight: 156, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
