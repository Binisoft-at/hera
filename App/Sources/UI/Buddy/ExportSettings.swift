import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import HeraCore

/// Settings → Export: files to keep, open in a spreadsheet or show to a doctor. They are made on this device.
struct ExportSettingsView: View {
    @Environment(AppModel.self) private var app

    fileprivate enum Part: String, CaseIterable, Identifiable {
        case entries, labs, strength, values, chats
        var id: String { rawValue }
    }

    @State private var files: [Part: ExportFile] = [:]
    @State private var empty: Set<Part> = []

    var body: some View {
        SettingsForm(title: tr("Export", "Exportieren")) {
            section(.entries, footer: tr("Journal, notes, programs, goals, experiments, own questions and measurements. Hera can read this file again.",
                                         "Journal, Notizen, Programme, Ziele, Experimente, eigene Fragen und Messwerte. Hera kann diese Datei wieder einlesen."))
            section(.labs, footer: tr("All values from your lab reports with their ranges. Hera can read this file again.",
                                      "Alle Werte aus deinen Laborbefunden mit ihren Bereichen. Hera kann diese Datei wieder einlesen."))
            section(.strength, footer: tr("Your gym sessions with every set. Hera can read this file again.", "Deine Krafttrainings mit jedem Satz. Hera kann diese Datei wieder einlesen."))
            section(.values, footer: tr("One row per day with all scores and measured values, for Numbers or Excel. In Hera they come from Apple Health again.",
                                        "Eine Zeile pro Tag mit allen Scores und Messwerten, für Numbers oder Excel. In Hera kommen sie wieder aus Apple Health."))
            section(.chats, footer: tr("All chats as one text file, to read and keep. Hera can't read this file again.", "Alle Chats als eine Textdatei zum Lesen und Aufheben. Hera kann diese Datei nicht wieder einlesen."))
            Section {} footer: {
                // Without the stack only the first one would be shown.
                VStack(alignment: .leading, spacing: Space.small) {
                    SettingsFooter(DataPlacesView.notInFiles)
                    SettingsFooter(DataPlacesView.noBackup)
                    SettingsFooter(tr("These files hold health data and aren't encrypted. Only give them to people you trust.", "Diese Dateien enthalten Gesundheitsdaten und sind nicht verschlüsselt. Gib sie nur Menschen, denen du vertraust."))
                }
            }
        }
        .task { await make() }
        .onDisappear { ExportFile.cleanUp() }
    }

    private func section(_ part: Part, footer: String) -> some View {
        Section {
            if let file = files[part] {
                ExportRow(file: file, label: label(part))
            } else if empty.contains(part) {
                label(part, note: tr("Nothing there yet", "Noch nichts da"))
            } else {
                HStack(spacing: Space.medium) {
                    label(part)
                    ProgressView().controlSize(.small)
                }
            }
        } footer: {
            SettingsFooter(footer)
        }
    }

    private func label(_ part: Part, note: String? = nil) -> SettingsLabel {
        switch part {
        case .entries: SettingsLabel(title: tr("Your entries", "Deine Einträge"), symbol: "book.fill", tint: ScoreKind.recovery.ink, note: note)
        case .labs: SettingsLabel(title: tr("Lab values", "Laborwerte"), symbol: "testtube.2", tint: ScoreKind.stress.ink, note: note)
        case .strength: SettingsLabel(title: ImportReview.Kind.strength.title, symbol: "dumbbell.fill", tint: ScoreKind.strain.ink, note: note)
        case .values: SettingsLabel(title: tr("Daily values", "Tageswerte"), symbol: "tablecells", tint: ScoreKind.energy.ink, note: note)
        case .chats: SettingsLabel(title: "Chats", symbol: "bubble.left.and.bubble.right.fill", tint: Palette.info, note: note)
        }
    }

    // MARK: Making the files

    private func make() async {
        ExportFile.cleanUp()
        let reports = app.store.labReports
        take(.labs, reports.isEmpty ? nil : LabCSV.export(reports, library: app.store.labLibrary), name: tr("Hera lab values", "Hera Laborwerte"))
        let strength = app.store.strength
        take(.strength, strength.isEmpty ? nil : StrengthFile.write(strength), name: tr("Hera gym sessions", "Hera Krafttrainings"))
        await makeChats()
        guard !Task.isCancelled else { return }

        // Years of entries, and of days with a hundred columns, take a moment.
        var everything = app.store.everythingAsFile
        everything.labs = []
        let entries = everything, modes = app.store.dayModes.marked(through: DayKey(Date()))
        let text = await Task.detached(priority: .userInitiated) { entries.isEmpty ? nil : entries.csv() }.value
        guard !Task.isCancelled else { return }
        take(.entries, text, name: tr("Hera entries", "Hera Einträge"))
        // Right after a start the days are still being calculated. "Nothing there yet" would be wrong then.
        while app.health.isPreparing {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
        }
        let series = app.health.series
        let table = await Task.detached(priority: .userInitiated) { series.isEmpty ? nil : DataExport.daily(series, modes: modes) }.value
        guard !Task.isCancelled else { return }
        take(.values, table, name: tr("Hera daily values", "Hera Tageswerte"))
    }

    private func makeChats() async {
        let chats = (try? await app.buddy.store.allChats(includesTrash: false)) ?? []
        take(.chats, chats.isEmpty ? nil : ChatTranscript.text(chats), name: "Hera Chats", type: .plainText)
    }

    private func take(_ part: Part, _ text: String?, name: String, type: UTType = .commaSeparatedText) {
        guard let text, let file = ExportFile(name: "\(name) \(DayKey(Date()).text)", text: text, type: type) else {
            empty.insert(part)
            return
        }
        files[part] = file
    }
}

/// A file in the app's temporary folder, there only while the page is open.
private struct ExportFile: Equatable {
    let url: URL
    let text: String
    let type: UTType

    private static var folder: URL { FileManager.default.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory) }

    init?(name: String, text: String, type: UTType) {
        let url = Self.folder.appending(path: name + (type == .plainText ? ".txt" : ".csv"), directoryHint: .notDirectory)
        let data = Self.data(text, type)
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: url, options: .atomic)
            #endif
        } catch {
            AppLog.error("An export couldn't be written: \(error.localizedDescription)", category: "export")
            return nil
        }
        self.url = url
        self.text = text
        self.type = type
    }

    static func data(_ text: String, _ type: UTType) -> Data {
        // With this mark Excel shows umlauts correctly.
        (type == .commaSeparatedText ? Data("\u{FEFF}".utf8) : Data()) + Data(text.utf8)
    }

    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}

/// iPhone and iPad: the share sheet, which can also save to Files. Mac: a save dialog.
private struct ExportRow: View {
    let file: ExportFile
    let label: SettingsLabel

    #if os(macOS)
    @State private var isSaving = false
    #endif

    var body: some View {
        #if os(macOS)
        Button { isSaving = true } label: { row("square.and.arrow.down") }
            .buttonStyle(.plain)
            .fileExporter(isPresented: $isSaving, document: ExportDocument(text: file.text, type: file.type), contentType: file.type,
                          defaultFilename: file.url.deletingPathExtension().lastPathComponent) { result in
                if case .failure(let error) = result { AppLog.error("An export couldn't be saved: \(error.localizedDescription)", category: "export") }
            }
        #else
        ShareLink(item: file.url) { row("square.and.arrow.up") }.buttonStyle(.plain)
        #endif
    }

    private func row(_ symbol: String) -> some View {
        HStack(spacing: Space.small) {
            label
            Image(systemName: symbol).foregroundStyle(Palette.accent).accessibilityHidden(true)
        }
        .contentShape(.rect)
    }
}

#if os(macOS)
private struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .plainText] }
    let text: String
    let type: UTType

    init(text: String, type: UTType) {
        self.text = text
        self.type = type
    }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
        type = configuration.contentType
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: ExportFile.data(text, type))
    }
}
#endif
