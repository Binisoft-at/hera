import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import HeraCore

/// The notes on top of the app, or in their own window on the Mac.
struct NotesSheet: View {
    @Environment(NotesDesk.self) private var desk

    var body: some View {
        @Bindable var desk = desk
        NavigationStack(path: $desk.path) {
            NotesListPage()
                #if os(iOS)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Close", "Schließen"), systemImage: "xmark") { desk.isOpen = false } }
                }
                #endif
        }
        .shortMessages(desk.toasts, bottomPadding: Space.large)
    }
}

private struct NotesPageView: View {
    let page: NotesPage

    var body: some View {
        switch page {
        // With its own identity: on the Mac ⌥⌘N begins a note while another one is open, and it would go on with that one's text.
        case .note(let id): NoteEditor(id: id).id(id)
        case .connection: NoteInboxPage()
        }
    }
}

/// All notes, and the way out for them: one file with everything, or the text alone.
struct NotesListPage: View {
    @Environment(AppModel.self) private var app
    /// nil in Settings, where the page stands inside another sheet.
    @Environment(NotesDesk.self) private var desk: NotesDesk?
    @AppStorage(TestNoteShelf.buttonKey) private var showsButton = true
    @State private var next = UUID()
    @State private var isExporting = false
    @State private var export: TestNoteExport?
    /// Why something couldn't be sent. It stays until it was read, because it says what to do.
    @State private var refusal: String?

    private var shelf: TestNoteShelf { app.testNotes }
    private var sender: TestNoteSender { app.noteSender }
    private var toasts: ToastCenter { desk?.toasts ?? app.toasts }

    var body: some View {
        SettingsForm(title: tr("Test notes", "Testnotizen")) {
            Section {
                if shelf.open.isEmpty {
                    EmptyHint(symbol: "note.text", title: tr("Nothing noted yet", "Noch nichts notiert"), message: hint)
                } else {
                    ForEach(shelf.open) { row($0) }
                }
            }
            if !shelf.open.isEmpty { handOver }
            if !shelf.exported.isEmpty { exported }
            if TestNoteShelf.isAvailable { button }
            if sender.isConnected { line }
        }
        .alert(tr("Not sent", "Nicht gesendet"), isPresented: Binding { refusal != nil } set: { if !$0 { refusal = nil } }) {} message: { Text(refusal ?? "") }
        .task { sender.look() }
        .navigationDestination(for: NotesPage.self) { NotesPageView(page: $0) }
        .toolbar {
            if TestNoteShelf.isAvailable { ToolbarItem(placement: .primaryAction) { link(to: .note(next)) { Label(tr("New note", "Neue Notiz"), systemImage: "square.and.pencil") } } }
        }
        .onAppear {
            next = UUID()
            // In a window of its own the notes are tidied when it closes. A note may just be opening on top of the list there.
            guard desk == nil, !shelf.isOnScreen else { return }
            shelf.tidy()
            shelf.load()
        }
        #if os(iOS)
        .sharesFile($export, at: \.file, sent: wasExported)
        #else
        .fileExporter(isPresented: Binding { export != nil } set: { if !$0 { export = nil } }, document: export.map { ZipDocument(file: $0.file) }, contentType: .zip,
                      defaultFilename: export?.file.deletingPathExtension().lastPathComponent) { [export] result in
            switch result {
            case .success: if let export { wasExported(export) }
            case .failure(let error): failed(error)
            }
        }
        #endif
    }

    private var button: some View {
        Section {
            Toggle(isOn: $showsButton) { SettingsTitle(PlatformInfo.isMac ? tr("Button in the toolbar", "Knopf in der Symbolleiste") : tr("Button on every page", "Knopf auf jeder Seite")) }
        } footer: {
            SettingsFooter(PlatformInfo.isMac ? tr("⌥⌘N writes a note too.", "Mit ⌥⌘N schreibst du auch eine Notiz.")
                : tr("Touch and hold it for this list, drag it to move it.", "Halte ihn für diese Liste gedrückt, zieh ihn zum Verschieben."))
        }
    }

    private var line: some View {
        Section {
            if let inbox = sender.lastComment { Link(destination: inbox) { SettingsActionLabel(tr("Look at it on GitHub", "Auf GitHub ansehen"), symbol: "arrow.up.right.square") } }
            link(to: .connection) { SettingsLabel(title: tr("Connection to Claude", "Verbindung zu Claude"), symbol: "link", tint: Palette.label) }
        }
    }

    private var hint: String {
        PlatformInfo.isMac ? tr("Write down what you notice. Hera adds a picture of the page.", "Schreib auf, was dir auffällt. Hera legt ein Bild der Seite dazu.")
            : tr("Tap the round button on any page. Hera adds a picture of it.", "Tippe auf einer beliebigen Seite auf den runden Knopf. Hera legt ein Bild davon dazu.")
    }

    /// The settings open their pages with links that hold the page. SwiftUI puts whatever a link with a value opens below those, so there the
    /// note would lie under this list.
    @ViewBuilder private func link<Face: View>(to page: NotesPage, @ViewBuilder label: () -> Face) -> some View {
        if desk == nil { NavigationLink(destination: NotesPageView(page: page), label: label) } else { NavigationLink(value: page, label: label) }
    }

    private func row(_ note: TestNote) -> some View {
        link(to: .note(note.id)) { NoteRow(note: note) }
            .swipeActions { Button(tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) { shelf.delete(note, says: toasts) }.tint(Palette.danger) }
            .contextMenu { Button(tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) { shelf.delete(note, says: toasts) } }
    }

    // MARK: Handing over

    @ViewBuilder private var handOver: some View {
        Section {
            if sender.isConnected {
                Button(action: send) { action(tr("Send to Claude", "An Claude senden"), symbol: "paperplane.fill", isWorking: sender.isSending) }
                    .disabled(sender.isSending)
                    .accessibilityIdentifier("testnotes.send")
            } else {
                link(to: .connection) {
                    SettingsLabel(title: tr("Send to Claude", "An Claude senden"), symbol: "paperplane.fill", note: tr("Set up once, then one tap is enough", "Einmal einrichten, dann reicht ein Tipp"))
                }
                .accessibilityIdentifier("testnotes.connect")
            }
        } footer: {
            if sender.isConnected {
                SettingsFooter(tr("Texts, pictures and Hera's log go to your private repository on GitHub. The chat with Claude reads them there.", "Texte, Bilder und Heras Protokoll gehen in dein privates Repository auf GitHub. Dort liest sie der Chat mit Claude."))
            }
        }
        Section {
            Button(action: makeFile) { action(tr("Export everything as a file", "Alles als Datei exportieren"), symbol: "square.and.arrow.up", isWorking: isExporting) }
                .disabled(isExporting)
                .accessibilityIdentifier("testnotes.export")
            Button(action: copyText) { SettingsActionLabel(tr("Copy the text only", "Nur den Text kopieren"), symbol: "doc.on.doc") }
        } footer: {
            VStack(alignment: .leading, spacing: Space.small) {
                SettingsFooter(tr("One ZIP file with your texts, the pictures and Hera's log.", "Eine ZIP-Datei mit deinen Texten, den Bildern und Heras Protokoll."))
                SettingsFooter(tr("The pictures can show your health values. Only give the file to people you trust.", "Die Bilder können deine Gesundheitswerte zeigen. Gib die Datei nur Menschen, denen du vertraust."))
            }
        }
    }

    private func action(_ title: String, symbol: String, isWorking: Bool) -> some View {
        HStack(spacing: Space.small) {
            SettingsActionLabel(title, symbol: symbol)
            if isWorking { ProgressView().controlSize(.small) }
        }
    }

    private var log: String { AppLog.exportText(appName: AppInfo.name, mode: app.mode) }

    private func send() {
        Task {
            let count = shelf.open.count
            if let problem = await sender.send(shelf, log: log) {
                refusal = problem
            } else {
                toasts.show(count == 1 ? tr("1 note sent", "1 Notiz gesendet") : tr("\(count) notes sent", "\(count) Notizen gesendet"), symbol: "checkmark.circle.fill")
            }
        }
    }

    private func makeFile() {
        isExporting = true
        Task {
            defer { isExporting = false }
            do { export = try await shelf.export(log: log) } catch { failed(error) }
        }
    }

    private func wasExported(_ export: TestNoteExport) {
        let count = export.notes.count
        withAnimation(.snappy) { shelf.wereExported(export.notes) }
        toasts.show(count == 1 ? tr("1 note exported", "1 Notiz exportiert") : tr("\(count) notes exported", "\(count) Notizen exportiert"), symbol: "checkmark.circle.fill")
    }

    private func failed(_ error: Error) {
        AppLog.error("The test notes couldn't be exported: \(error.localizedDescription)", category: "notes")
        toasts.show(tr("That didn't work. Try again.", "Das hat nicht geklappt. Versuch es noch einmal."), symbol: "exclamationmark.triangle.fill")
    }

    private func copyText() {
        Clipboard.copy(TestNoteBundle(shelf.open, on: Date()).text(withFiles: false))
        toasts.show(tr("Copied, without the pictures", "Kopiert, ohne die Bilder"), symbol: "doc.on.doc")
    }

    private var exported: some View {
        Section {
            ForEach(shelf.exported) { row($0) }
            Button(role: .destructive) { withAnimation(.snappy) { shelf.deleteExported() } } label: { SettingsActionLabel(tr("Delete these notes", "Diese Notizen löschen"), symbol: "trash", isDanger: true) }
        } header: {
            SettingsHeader(tr("Handed over", "Weitergegeben"))
        } footer: {
            SettingsFooter(tr("They go by themselves after \(TestNote.daysAfterExport) days.", "Nach \(TestNote.daysAfterExport) Tagen verschwinden sie von selbst."))
        }
    }
}

private struct NoteRow: View {
    let note: TestNote
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: Space.medium) {
            if let picture = note.files.first(where: TestNote.isPicture) {
                NotePicture(file: app.testNotes.url(of: picture, in: note), size: CGSize(width: 44, height: 60))
            } else {
                SymbolBadge(symbol: "note.text", size: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                let isEmpty = note.text.allSatisfy(\.isWhitespace)
                Text(isEmpty ? tr("Without words", "Ohne Text") : note.text).foregroundStyle(isEmpty ? Palette.label : Palette.text).lineLimit(3)
                HStack(spacing: Space.small) {
                    Text("\(note.place.title) · \(CircleTexts.ago(note.writtenAt, now: Date()))")
                    if note.files.count > 1 { Label("\(note.files.count)", systemImage: "paperclip").labelStyle(.titleAndIcon).accessibilityLabel(tr("\(note.files.count) files", "\(note.files.count) Dateien")) }
                }
                .font(.footnote)
                .foregroundStyle(Palette.label)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A small copy of a picture, read away from the main thread.
struct NotePicture: View {
    let file: URL
    let size: CGSize
    /// Another number after the picture was drawn on.
    var version = 0

    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?

    var body: some View {
        Color.clear
            .overlay(alignment: .top) { if let image { Image(decorative: image, scale: scale).resizable().scaledToFill() } }
            .frame(width: size.width, height: size.height)
            .background(Palette.raised)
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline) }
            .task(id: "\(file.path)#\(version)") {
                let longest = max(size.width, size.height) * scale * 1.5
                image = await Task.detached { [file] in TestPicture.thumbnail(file, longest: longest) }.value
            }
            .accessibilityHidden(true)
    }
}

#if os(macOS)
private struct ZipDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip] }
    let file: URL

    init(file: URL) { self.file = file }

    /// Only ever written.
    init(configuration: ReadConfiguration) throws { throw CocoaError(.featureUnsupported) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { try FileWrapper(url: file) }
}
#endif
