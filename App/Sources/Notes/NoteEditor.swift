import SwiftUI
import PhotosUI
import QuickLook
import BinisoftKit
import HeraCore

/// One note. There is nothing to confirm: every letter is kept at once, and a note nobody wrote anything in goes by itself.
struct NoteEditor: View {
    let id: UUID

    @Environment(AppModel.self) private var app
    @Environment(NotesDesk.self) private var desk: NotesDesk?
    @Environment(\.dismiss) private var dismiss
    @State private var note: TestNote?
    @State private var picked: [PhotosPickerItem] = []
    @State private var isChoosingFile = false
    @State private var shown: URL?
    /// Raised when a picture was drawn on.
    @State private var version = 0
    @FocusState private var isWriting: Bool

    private var shelf: TestNoteShelf { app.testNotes }
    private var toasts: ToastCenter { desk?.toasts ?? app.toasts }

    var body: some View {
        HeraPage(spacing: Space.large, topOnMac: Space.large) {
            if let note {
                HeraCard { words }
                if !note.files.isEmpty { files(note) }
                adding
                Text("\(note.place.title) · \(CircleTexts.ago(note.writtenAt, now: Date())) · Hera \(note.device.version)").font(.footnote).foregroundStyle(Palette.label)
            }
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        .modifier(PictureMarking(file: $shown) { mark($0) })
        #else
        .quickLookPreview($shown)
        #endif
        .navigationTitle(tr("Test note", "Testnotiz"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button(tr("Delete", "Löschen"), systemImage: "trash", action: delete) }
            #if os(iOS)
            if let desk { ToolbarItem(placement: .confirmationAction) { Button(tr("Done", "Fertig"), systemImage: "checkmark") { desk.isOpen = false } } }
            #endif
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            for file in (try? result.get()) ?? [] { add { try shelf.add(file: file, to: &$0) } }
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task {
                for item in items {
                    let data = try? await item.loadTransferable(type: Data.self)
                    add { note in
                        guard let data else { throw TestNoteShelf.Failure.unreadable }
                        try shelf.add(picture: data, to: &note)
                    }
                }
            }
        }
        .onChange(of: note) { save() }
        .task {
            guard note == nil else { return }
            note = shelf.note(id) ?? shelf.begin(id, at: app.notePlace, on: .current(screen: desk?.screen() ?? []))
            guard note?.text.isEmpty == true else { return }
            // The keyboard doesn't come up while the page is still sliding in.
            try? await Task.sleep(for: .milliseconds(500))
            isWriting = true
        }
    }

    // MARK: Words

    private var words: some View {
        TextField(tr("What did you notice?", "Was ist dir aufgefallen?"), text: Binding { note?.text ?? "" } set: { note?.text = $0 }, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(5...)
            .foregroundStyle(Palette.text)
            .focused($isWriting)
            .accessibilityIdentifier("testnotes.text")
    }

    /// Whoever adds something to an exported note wants to hand it over again.
    private func save() {
        guard var note, note != shelf.note(id) else { return }
        note.exportedAt = nil
        shelf.save(note)
        self.note = note
    }

    private func delete() {
        guard let note else { return }
        self.note = nil
        shelf.delete(note, says: toasts)
        dismiss()
    }

    // MARK: Pictures and files

    private func files(_ note: TestNote) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Space.medium) { ForEach(note.files, id: \.self) { tile($0, of: note) } }.padding(.horizontal, Space.page)
            }
            .scrollIndicators(.never)
            .padding(.horizontal, -Space.page)
            #if os(iOS)
            if note.files.contains(where: TestNote.isPicture) {
                Text(tr("Tap a picture to draw on it.", "Tippe auf ein Bild, um darauf zu zeichnen.")).font(.footnote).foregroundStyle(Palette.label)
            }
            #endif
        }
    }

    private func tile(_ file: String, of note: TestNote) -> some View {
        let url = shelf.url(of: file, in: note), name = file == TestNote.pageFile ? tr("Picture of the page", "Bild der Seite") : file
        return Button { shown = url } label: {
            if TestNote.isPicture(file) {
                NotePicture(file: url, size: CGSize(width: 104, height: 150), version: version)
            } else {
                VStack(spacing: Space.small) {
                    Image(systemName: "doc.fill").font(.title2).foregroundStyle(Palette.label)
                    Text(file).font(.caption).foregroundStyle(Palette.body).lineLimit(3)
                }
                .padding(Space.small)
                .frame(width: 104, height: 150)
                .background(Palette.raised, in: .rect(cornerRadius: 10, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .overlay(alignment: .topTrailing) {
            Button { withAnimation(.snappy) { self.note?.files.removeAll { $0 == file } } } label: {
                Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(Palette.card, Palette.body).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Remove \(name)", "\(name) entfernen"))
        }
    }

    private var adding: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.medium) { addButtons }
            VStack(alignment: .leading, spacing: Space.medium) { addButtons }
        }
        .buttonStyle(.hera)
    }

    @ViewBuilder private var addButtons: some View {
        PhotosPicker(selection: $picked, matching: .images) { Label(tr("Picture", "Bild"), systemImage: "photo.badge.plus") }
        Button(tr("File", "Datei"), systemImage: "paperclip") { isChoosingFile = true }
    }

    private func add(_ work: (inout TestNote) throws -> Void) {
        guard var changed = note else { return }
        do {
            try work(&changed)
            withAnimation(.snappy) { note = changed }
        } catch TestNoteShelf.Failure.tooLarge {
            toasts.show(tr("The file is too large, 25 MB at most", "Die Datei ist zu groß, höchstens 25 MB"), symbol: "exclamationmark.triangle.fill")
        } catch {
            AppLog.error("Nothing could be added to a test note: \(error.localizedDescription)", category: "notes")
            toasts.show(tr("That couldn't be read", "Das ließ sich nicht lesen"), symbol: "exclamationmark.triangle.fill")
        }
    }

    private func mark(_ file: URL) {
        version += 1
        note?.isMarked = true
        // A picture that was marked before changes nothing else in the note, and so it would stay among the exported ones.
        note?.exportedAt = nil
    }
}

#if os(iOS)
/// The system's own preview, with its pencil for pictures. What is drawn goes straight into the file.
private struct PictureMarking: ViewModifier {
    @Binding var file: URL?
    let changed: (URL) -> Void

    func body(content: Content) -> some View { content.background(MarkingHost(file: $file, changed: changed).accessibilityHidden(true)) }
}

private struct MarkingHost: UIViewControllerRepresentable {
    @Binding var file: URL?
    let changed: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        return host
    }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.changed = changed
        coordinator.closed = { file = nil }
        guard let file, coordinator.file != file else { return }
        coordinator.file = file
        let preview = QLPreviewController()
        preview.dataSource = coordinator
        preview.delegate = coordinator
        Task { @MainActor in host.present(preview, animated: true) }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
        var file: URL?
        var changed: (URL) -> Void = { _ in }
        var closed: () -> Void = {}

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { file == nil ? 0 : 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { (file ?? URL(filePath: "/")) as NSURL }

        func previewController(_ controller: QLPreviewController, editingModeFor item: any QLPreviewItem) -> QLPreviewItemEditingMode {
            TestNote.isPicture(file?.lastPathComponent ?? "") ? .updateContents : .disabled
        }

        func previewController(_ controller: QLPreviewController, didUpdateContentsOf item: any QLPreviewItem) { if let file { changed(file) } }

        func previewControllerDidDismiss(_ controller: QLPreviewController) {
            file = nil
            closed()
        }
    }
}
#endif
