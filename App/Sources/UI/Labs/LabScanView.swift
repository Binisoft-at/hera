import SwiftUI
import PhotosUI
import BinisoftKit
import HeraCore

/// Reads a lab report: photo, PDF, picture, text or a table. The person checks the rows before saving. Only names Hera doesn't know can leave the device (`LabPrivacyLine`).
struct LabScanView: View {
    /// Files or a text that another page already has.
    var files: [URL] = []
    var text: String?

    @Environment(AppModel.self) private var app
    @State private var scan = LabScan()
    @State private var isStarted = false
    @State private var password = ""

    var body: some View {
        @Bindable var scan = scan
        Group {
            switch scan.step {
            case .choose: LabSourcePage(scan: scan)
            case .reading: LabReadingPage(progress: scan.progress) { scan.reset() }
            case .review: LabReviewPage(scan: scan)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .respectsReduceMotion()
        .navigationTitle(scan.step == .review ? tr("Check the values", "Werte prüfen") : tr("Read a report", "Befund einlesen"))
        .inlineNavigationTitle()
        .alert(scan.lockedName.map { tr("“\($0)” has a password", "„\($0)“ hat ein Passwort") } ?? tr("This PDF has a password", "Dieses PDF hat ein Passwort"), isPresented: $scan.isAskingPassword) {
            SecureField(tr("Password", "Passwort"), text: $password)
            Button(tr("Open", "Öffnen")) {
                scan.unlock(password, context: app.labContext)
                password = ""
            }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {
                scan.leaveLocked()
                password = ""
            }
        } message: {
            Text(scan.problem ?? tr("Many laboratories use your date of birth or your insurance number. Hera doesn't keep it.",
                                    "Viele Labore nehmen dein Geburtsdatum oder deine Versicherungsnummer. Hera merkt sich das Passwort nicht."))
        }
        .interactiveDismissDisabled(scan.step == .review)
        .onDisappear { if scan.step == .reading { scan.reset() } }
        .task {
            guard !isStarted else { return }
            isStarted = true
            if !files.isEmpty { await LabInput.take(files, into: scan, app) } else if let text = text ?? AppModel.demoLabText {
                scan.pastedText = text
                scan.read(text: text, context: app.labContext)
            }
        }
    }
}

/// Brings chosen files into the reader.
@MainActor
enum LabInput {
    static func take(_ urls: [URL], into scan: LabScan, _ app: AppModel) async {
        let (files, unread) = await LabFileLoader.load(urls)
        scan.read(files, unread: unread, context: app.labContext)
    }
}

/// While pages are read: how far it is, and where the report goes.
private struct LabReadingPage: View {
    let progress: Double
    let cancel: () -> Void

    var body: some View {
        HeraPage {
            VStack(spacing: Space.large) {
                BuddyFigure(mood: .thinking, size: 112)
                Text(tr("I'm reading your report", "Ich lese deinen Befund")).font(.title2.weight(.semibold)).foregroundStyle(Palette.text)
                ProgressView(value: progress).tint(Palette.info).frame(maxWidth: 260)
                    .accessibilityLabel(tr("Reading", "Wird gelesen"))
                LabPrivacyLine(isCentred: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, Space.section * 2)
        }
        .safeAreaInset(edge: .bottom) {
            Button(tr("Stop reading", "Einlesen abbrechen"), action: cancel)
                .buttonStyle(.hera).controlSize(.large)
                .padding(.vertical, Space.large)
        }
    }
}

/// Where the report goes, on every page of the reading. Another sentence once Claude may help with names.
struct LabPrivacyLine: View {
    @Environment(AppModel.self) private var app
    /// Under a centred text the lock belongs to the first word. Beside a wrapped text it would stand alone at the edge.
    var isCentred = false

    private var words: String {
        app.buddy.asksClaudeForNames
            ? tr("I read on this device. Claude only gets the names of tests I don't know, with unit, range and heading, but no results. I don't keep the image.",
                 "Ich lese auf diesem Gerät. Claude bekommt nur die Namen von Tests, die ich nicht kenne, mit Einheit, Bereich und Überschrift, aber keine Ergebnisse. Das Bild behalte ich nicht.")
            : tr("Everything stays on this device. I don't keep the image.", "Alles bleibt auf diesem Gerät. Das Bild behalte ich nicht.")
    }

    var body: some View {
        Group {
            if isCentred {
                Text("\(Image(systemName: "lock.fill")) \(words)").accessibilityLabel(words)
            } else {
                Label(words, systemImage: "lock.fill")
            }
        }
        .font(.footnote)
        .foregroundStyle(Palette.label)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The ways in.
private struct LabSourcePage: View {
    @Bindable var scan: LabScan

    @Environment(AppModel.self) private var app
    @State private var isChoosingFile = false
    @State private var isTyping = false
    @State private var isAskingAI = false
    @State private var isEntering = false
    @State private var isDropping = false
    #if os(iOS)
    @State private var isShowingCamera = false
    @State private var taken: [Data] = []
    @State private var photos: [PhotosPickerItem] = []
    #endif

    var body: some View {
        HeraPage(spacing: Space.large) {
            // One figure of Hera: either she says what to do, or she says what went wrong.
            if let problem = scan.problem, !scan.isAskingPassword { trouble(problem) } else { hero }
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    #if os(iOS)
                    if LabCamera.isSupported {
                        way("camera.fill", tr("Take photos", "Fotografieren"), tr("Several pages in a row", "Mehrere Seiten hintereinander")) { isShowingCamera = true }
                        divider
                    }
                    photoPicker
                    divider
                    #endif
                    way("doc.fill", tr("Choose a file", "Datei wählen"), tr("PDF, picture or CSV", "PDF, Bild oder CSV")) { isChoosingFile = true }
                    divider
                    way("doc.on.clipboard", tr("Paste text", "Text einfügen"), tr("From a patient portal or an e-mail", "Aus Patientenportal oder E-Mail")) { isTyping = true }
                    divider
                    way("square.and.pencil", tr("Enter by hand", "Von Hand eintragen"), tr("One value after the other", "Einen Wert nach dem anderen")) { isEntering = true }
                }
            }
            HeraCard(padding: 0) {
                way("sparkles", tr("Let another AI read it", "Eine andere KI lesen lassen"),
                    tr("Copy an instruction, paste the table", "Anleitung kopieren, Tabelle einfügen")) { isAskingAI = true }
            }
            if PlatformInfo.isMac { macNote }
        }
        .modifier(LabDrop(isTargeted: $isDropping) { urls in
            Task { await LabInput.take(urls, into: scan, app) }
        })
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: LabFileLoader.types, allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            Task { await LabInput.take(urls, into: scan, app) }
        }
        .sheet(isPresented: $isTyping) { LabTextSheet(text: $scan.pastedText) { scan.read(text: $0, context: app.labContext) }.environment(app).tint(Palette.accent) }
        .sheet(isPresented: $isAskingAI) {
            LabPromptSheet(prompt: LabCSV.prompt(library: app.store.labLibrary), answer: $scan.pastedAnswer) { scan.read(text: $0, context: app.labContext) }
                .tint(Palette.accent)
        }
        .sheet(isPresented: $isEntering) { LabEntrySheet(markerID: nil).environment(app).tint(Palette.accent) }
        #if os(iOS)
        .fullScreenCover(isPresented: $isShowingCamera, onDismiss: readTaken) {
            LabCamera { pages in
                taken = pages
                isShowingCamera = false
            }
            .ignoresSafeArea()
        }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            Task { await take(items) }
        }
        #endif
    }

    private var hero: some View {
        VStack(spacing: Space.medium) {
            BuddyFigure(mood: .idle, size: 84)
            Text(tr("Show me your report", "Zeig mir deinen Befund")).font(.title2.weight(.semibold)).foregroundStyle(Palette.text)
            Text(tr("I read the table and match the tests. You check the numbers, then I explain them.", "Ich lese die Tabelle und ordne die Tests zu. Du prüfst die Zahlen, dann erkläre ich sie dir."))
                .font(.subheadline).foregroundStyle(Palette.body)
            LabPrivacyLine(isCentred: true)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.top, Space.large)
    }

    /// What went wrong with a way out, and that nothing is lost by it.
    private func trouble(_ problem: String) -> some View {
        let isTextKept = !scan.pastedText.isEmpty || !scan.pastedAnswer.isEmpty
        let kept = isTextKept ? tr("Your saved values are unchanged, and your pasted text is still there.", "Deine gesicherten Werte sind unverändert, und dein eingefügter Text ist noch da.")
            : tr("Your saved values are unchanged.", "Deine gesicherten Werte sind unverändert.")
        return HeraCard {
            BuddyCard(mood: .supportive, title: tr("That didn't work", "Das hat nicht geklappt"), text: problem) {
                NoteLine(symbol: "checkmark.circle", text: kept)
                LabPrivacyLine()
            }
        }
        .padding(.top, Space.small)
        .transition(.opacity)
    }

    private var macNote: some View {
        Text(tr("You can also drop a PDF here. A report you read on this Mac stays on this Mac. To see it everywhere, read it on your iPhone.",
                "Du kannst ein PDF auch hierher ziehen. Ein Befund, den du hier einliest, bleibt auf diesem Mac. Überall siehst du ihn, wenn du ihn am iPhone einliest."))
            .font(.footnote)
            .foregroundStyle(Palette.label)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    private var divider: some View { Hairline().padding(.leading, Space.large + 36 + Space.medium) }

    private func way(_ symbol: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { LabWayLabel(symbol: symbol, title: title, detail: detail) }.buttonStyle(.plain)
    }

    #if os(iOS)
    private var photoPicker: some View {
        PhotosPicker(selection: $photos, maxSelectionCount: 12, matching: .images) {
            LabWayLabel(symbol: "photo.on.rectangle", title: tr("Choose photos", "Fotos wählen"), detail: tr("From your photo library", "Aus deiner Fotomediathek"))
        }
        .buttonStyle(.plain)
    }

    /// Starts once the camera is gone, because the page behind it changes then.
    private func readTaken() {
        let pages = taken
        taken = []
        if !pages.isEmpty { scan.read(pages.map { LabFile(kind: .image, data: $0) }, context: app.labContext) }
    }

    private func take(_ items: [PhotosPickerItem]) async {
        var files: [LabFile] = [], unread: [String] = []
        for (index, item) in items.enumerated() {
            if let data = try? await item.loadTransferable(type: Data.self) { files.append(LabFile(kind: .image, data: data)) } else {
                unread.append(tr("photo \(index + 1)", "Foto \(index + 1)"))
            }
        }
        scan.read(files, unread: unread, context: app.labContext)
    }
    #endif
}

private struct LabWayLabel: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: symbol, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(Palette.text)
                Text(detail).font(.footnote).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Space.small)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.large)
        .padding(.vertical, Space.medium)
        .frame(minHeight: 64)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Files can be dropped anywhere on the page, on the Mac and the iPad.
private struct LabDrop: ViewModifier {
    @Binding var isTargeted: Bool
    let take: ([URL]) -> Void

    func body(content: Content) -> some View {
        content
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty else { return false }
                take(files)
                return true
            } isTargeted: { isTargeted = $0 }
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: Space.corner, style: .continuous)
                        .strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                        .padding(Space.small)
                        .allowsHitTesting(false)
                }
            }
    }
}
