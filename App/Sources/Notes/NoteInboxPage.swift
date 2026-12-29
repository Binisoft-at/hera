import SwiftUI
import BinisoftKit
import HeraCore

/// Connects the test notes with the private repository that a chat with Claude follows. All Binisoft apps use the same one.
struct NoteInboxPage: View {
    @Environment(AppModel.self) private var app
    @Environment(NotesDesk.self) private var desk: NotesDesk?
    @Environment(\.dismiss) private var dismiss
    @State private var repository = TestNoteInbox.usualRepository
    @State private var token = ""
    @State private var problem: String?
    @State private var isAsking = false
    @FocusState private var isTyping: Bool

    private var sender: TestNoteSender { app.noteSender }
    private var toasts: ToastCenter { desk?.toasts ?? app.toasts }

    var body: some View {
        SettingsForm(title: tr("Connect with Claude", "Mit Claude verbinden")) {
            if sender.isConnected {
                Section {
                    SettingsLabel(title: tr("Connected", "Verbunden"), symbol: "checkmark.circle.fill", tint: Palette.better, note: tr("One tap in the list sends your notes", "Ein Tipp in der Liste sendet deine Notizen"))
                    Button(role: .destructive) { sender.disconnect() } label: { SettingsActionLabel(tr("Disconnect", "Verbindung trennen"), symbol: "xmark.circle", isDanger: true) }
                } footer: {
                    SettingsFooter(tr("This disconnects all Binisoft apps on your devices. The token stays valid until you delete it on GitHub.", "Das trennt alle Binisoft-Apps auf deinen Geräten. Der Token gilt weiter, bis du ihn auf GitHub löschst."))
                }
            }
            Section {
                step(1, tr("Make a token on GitHub. Name and permissions are already filled in.", "Erstelle auf GitHub einen Token. Name und Rechte sind schon ausgefüllt."))
                Link(destination: TestNoteInbox.tokenPage(for: repository)) { SettingsActionLabel(tr("Open GitHub", "GitHub öffnen"), symbol: "arrow.up.right.square") }
                step(2, tr("At Repository access choose “Only select repositories” and then test-notes.", "Wähle bei Repository access „Only select repositories“ und dann test-notes."))
                step(3, tr("Tap Generate token and copy it. GitHub shows it only once.", "Tippe auf Generate token und kopiere ihn. GitHub zeigt ihn nur einmal."))
            }
            Section {
                TextField("Repository", text: $repository, prompt: Text(verbatim: TestNoteInbox.usualRepository).foregroundStyle(Palette.axis))
                    .plainTyping()
                    .focused($isTyping)
                    .accessibilityIdentifier("testnotes.repository")
                SecureField("Token", text: $token, prompt: Text(verbatim: "github_pat_…").foregroundStyle(Palette.axis))
                    .plainTyping()
                    .focused($isTyping)
                    .submitLabel(.go)
                    .onSubmit(connect)
                    // Pasted, so there is nothing left to type, and the keyboard would only lie on the button.
                    .onChange(of: token) { old, new in
                        problem = nil
                        if new.count > old.count + 1, inbox != nil { isTyping = false }
                    }
                    .accessibilityIdentifier("testnotes.token")
                Button(action: connect) {
                    HStack(spacing: Space.small) {
                        SettingsActionLabel(tr("Check and connect", "Prüfen und verbinden"), symbol: "link")
                        if isAsking { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(isAsking)
                .accessibilityIdentifier("testnotes.save")
            } footer: {
                VStack(alignment: .leading, spacing: Space.small) {
                    if let problem { SettingsFooter(problem) }
                    SettingsFooter(tr("The token only opens this one repository. It is kept in your iCloud Keychain, and your other Binisoft apps use it too.",
                                      "Der Token öffnet nur dieses eine Repository. Er liegt in deinem iCloud-Schlüsselbund, und deine anderen Binisoft-Apps verwenden ihn mit."))
                    SettingsFooter(tr("What you send is on GitHub, a company in the USA: your texts and pictures, the page, the time, your device and Hera's log. The pictures can show your health values. They stay there until you delete the repository.",
                                      "Was du sendest, liegt bei GitHub, einer Firma in den USA: deine Texte und Bilder, die Seite, die Zeit, dein Gerät und Heras Protokoll. Die Bilder können deine Gesundheitswerte zeigen. Sie bleiben dort, bis du das Repository löschst."))
                }
            }
        }
        .task { sender.look() }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Text("\(number)").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.accent).monospacedDigit()
            Text(text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var inbox: TestNoteInbox? { try? TestNoteInbox.read(repository: repository, token: token).get() }

    private func connect() {
        guard !isAsking else { return }
        isTyping = false
        switch TestNoteInbox.read(repository: repository, token: token) {
        case .success(let inbox):
            problem = nil
            isAsking = true
            Task {
                problem = await sender.connect(inbox)
                isAsking = false
                guard problem == nil else { return }
                token = ""
                toasts.show(tr("Connected", "Verbunden"), symbol: "checkmark.circle.fill")
                dismiss()
            }
        case .failure(.noRepository): problem = tr("The repository is missing, for example \(TestNoteInbox.usualRepository).", "Es fehlt das Repository, zum Beispiel \(TestNoteInbox.usualRepository).")
        case .failure(.noToken): problem = tr("The token is missing. It begins with github_pat_.", "Es fehlt der Token. Er beginnt mit github_pat_.")
        }
    }
}

private extension View {
    /// Nothing that corrects, completes or capitalises.
    func plainTyping() -> some View {
        autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .keyboardType(.asciiCapable)
            #endif
    }
}
