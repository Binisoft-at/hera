import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import HeraCore

/// A complete Hera file to look at, to try and to change.
struct ImportExamplePage: View {
    @Environment(AppModel.self) private var app
    @State private var reader = ImportReader()

    private var example: String { HeraPrompt.full.exampleFile(german: HeraLanguage.isGerman) }

    var body: some View {
        HeraPage(spacing: Space.section) {
            StartText(tr("A Hera file is a table with one thing per row. The column “type” says what it is. Columns you don't need stay empty or are left out.",
                         "Eine Hera-Datei ist eine Tabelle mit einer Sache pro Zeile. Die Spalte „type“ sagt, was es ist. Spalten, die du nicht brauchst, bleiben leer oder fehlen ganz."))
            VStack(spacing: Space.medium) {
                Button { reader.read(example, store: app.store, name: tr("Example file", "Beispieldatei")) } label: {
                    Label(tr("Try the import", "Import ausprobieren"), systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.heraMain).controlSize(.large)
                StartCopyButton(title: tr("Copy the example", "Beispiel kopieren")) { example }
                Text(tr("Nothing is saved before you tap Import.", "Gespeichert wird erst, wenn du auf „Importieren“ tippst.")).font(.footnote).foregroundStyle(Palette.label)
            }
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("What a row can be", "Was eine Zeile sein kann"))
                StartList(items: HeraRowType.allCases.map(TypeRow.init), inset: Space.large) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.type.rawValue).font(.subheadline.monospaced().weight(.semibold)).foregroundStyle(Palette.text)
                        Text(row.type.help.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Space.small)
                }
            }
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("The example", "Das Beispiel"))
                HeraCard {
                    ScrollView(.horizontal) {
                        Text(example).font(.caption.monospaced()).foregroundStyle(Palette.body).textSelection(.enabled).fixedSize()
                    }
                }
            }
        }
        .navigationTitle(tr("Example file", "Beispieldatei"))
        .inlineNavigationTitle()
        .importFlow(reader)
    }

    private struct TypeRow: Identifiable {
        let type: HeraRowType
        var id: String { type.rawValue }
    }
}

// MARK: - Taking the data along

/// All own entries as one Hera file, or one kind at a time.
struct ImportExportPage: View {
    @Environment(AppModel.self) private var app
    @State private var files: [HeraExportFile]?

    var body: some View {
        HeraPage(spacing: Space.section) {
            StartText(tr("The files are made on this device. They hold health data and aren't encrypted, so only give them to people you trust.",
                         "Die Dateien entstehen auf diesem Gerät. Sie enthalten Gesundheitsdaten und sind nicht verschlüsselt. Gib sie nur Menschen, denen du vertraust."))
            if let files {
                if let all = files.first(where: { $0.kind == nil }) {
                    HeraCard { HeraExportRow(file: all) }
                    let parts = files.filter { $0.kind != nil }
                    VStack(alignment: .leading, spacing: Space.medium) {
                        SectionTitle(tr("Only one part", "Nur ein Teil"))
                        StartList(items: parts) { HeraExportRow(file: $0) }
                    }
                } else {
                    EmptyHint(hera: .encouraging, symbol: "tray", title: tr("Nothing to take along yet", "Noch nichts zum Mitnehmen"),
                              message: tr("Your journal, programs, measurements and lab values appear here once you have entered something.",
                                          "Journal, Programme, Messwerte und Laborwerte stehen hier, sobald du etwas eingetragen hast."),
                              actionTitle: tr("Open today's journal", "Heutiges Journal öffnen")) { app.openTodaysJournal() }
                }
            } else {
                ProgressView(tr("Making the files", "Dateien werden erstellt")).frame(maxWidth: .infinity).padding(.vertical, Space.section)
            }
            Text([tr("Values from Apple Health aren't in here: a new device reads them again. As a table for a spreadsheet you find them in Settings under Export.",
                     "Werte aus Apple Health fehlen hier, ein neues Gerät liest sie wieder ein. Als Tabelle für Numbers oder Excel findest du sie in den Einstellungen unter „Exportieren“."),
                  DataPlacesView.notInFiles, DataPlacesView.noBackup].joined(separator: "\n\n"))
                .font(.footnote).foregroundStyle(Palette.label).padding(.horizontal, 4)
        }
        .navigationTitle(tr("Take my data with me", "Meine Daten mitnehmen"))
        .inlineNavigationTitle()
        .task { await make() }
        .onDisappear { HeraExportFile.cleanUp() }
    }

    private func make() async {
        let everything = app.store.everythingAsFile, strength = app.store.strength, day = DayKey(Date()).text
        let made = await Task.detached(priority: .userInitiated) { () -> [HeraExportFile] in
            HeraExportFile.cleanUp()
            var files: [HeraExportFile] = []
            if !everything.isEmpty, let all = HeraExportFile(kind: nil, count: nil, day: day, text: everything.csv()) { files.append(all) }
            for kind in ImportReview.Kind.allCases {
                let count = kind == .strength ? strength.count : everything.count(kind)
                guard count > 0 else { continue }
                let text = kind == .strength ? StrengthFile.write(strength) : everything.only(kind).csv()
                if let file = HeraExportFile(kind: kind, count: count, day: day, text: text) { files.append(file) }
            }
            return files
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) { files = made }
    }
}

/// A file in the app's temporary folder, there only while the page is open.
struct HeraExportFile: Identifiable, Sendable {
    /// nil = everything in one file.
    let kind: ImportReview.Kind?
    let count: Int?
    let url: URL
    let text: String

    var id: String { kind?.rawValue ?? "everything" }

    var title: String { kind?.title ?? tr("Everything in one file", "Alles in einer Datei") }

    var detail: String {
        if let count { return count == 1 ? tr("1 entry", "1 Eintrag") : tr("\(count) entries", "\(count) Einträge") }
        return tr("Programs, goals, journal, measurements and lab values. Hera can read it again.", "Programme, Ziele, Journal, Messwerte und Laborwerte. Hera kann sie wieder einlesen.")
    }

    init?(kind: ImportReview.Kind?, count: Int?, day: String, text: String) {
        let name = "Hera" + (kind.map { " " + $0.title } ?? "") + " " + day
        let url = Self.folder.appending(path: name + ".csv", directoryHint: .notDirectory)
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            #if os(iOS)
            try Self.data(text).write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try Self.data(text).write(to: url, options: .atomic)
            #endif
        } catch {
            AppLog.error("An export couldn't be written: \(error.localizedDescription)", category: "export")
            return nil
        }
        self.kind = kind
        self.count = count
        self.url = url
        self.text = text
    }

    /// With the mark at the start Excel shows umlauts correctly.
    static func data(_ text: String) -> Data { Data("\u{FEFF}".utf8) + Data(text.utf8) }
    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }
    private static var folder: URL { FileManager.default.temporaryDirectory.appending(path: "TakeAlong", directoryHint: .isDirectory) }
}

/// iPhone and iPad: the share sheet, which can also save to Files. Mac: a save dialog.
private struct HeraExportRow: View {
    let file: HeraExportFile

    #if os(macOS)
    @State private var isSaving = false
    #endif

    var body: some View {
        #if os(macOS)
        Button { isSaving = true } label: { row("square.and.arrow.down") }
            .buttonStyle(.plain)
            .fileExporter(isPresented: $isSaving, document: HeraExportDocument(text: file.text), contentType: .commaSeparatedText,
                          defaultFilename: file.url.deletingPathExtension().lastPathComponent) { result in
                if case .failure(let error) = result { AppLog.error("An export couldn't be saved: \(error.localizedDescription)", category: "export") }
            }
        #else
        ShareLink(item: file.url) { row("square.and.arrow.up") }.buttonStyle(.plain)
        #endif
    }

    private func row(_ symbol: String) -> some View {
        StartRow(symbol: file.symbol, tint: file.kind == nil ? Palette.accent : Palette.label, title: file.title, detail: file.detail, trailing: symbol)
    }
}

private extension HeraExportFile {
    var symbol: String {
        switch kind {
        case nil: "archivebox.fill"
        case .program: "flag.fill"
        case .session: "play.circle.fill"
        case .goal: "target"
        case .experiment: "flask.fill"
        case .factor: "questionmark.bubble.fill"
        case .measurement: "ruler.fill"
        case .journal: "book.fill"
        case .lab: "testtube.2"
        case .strength: "dumbbell.fill"
        }
    }
}

#if os(macOS)
private struct HeraExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: HeraExportFile.data(text))
    }
}
#endif
