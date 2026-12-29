import SwiftUI
import BinisoftKit
import HeraCore

/// Connects the test notes with a task in the person's Claude account: where to find address and token, and two fields for them.
struct NoteLinePage: View {
    @Environment(AppModel.self) private var app
    @Environment(NotesDesk.self) private var desk: NotesDesk?
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var token = ""
    @State private var problem: String?

    private static let tasks = URL(string: "https://claude.ai/code/routines")!

    private var sender: TestNoteSender { app.noteSender }
    private var toasts: ToastCenter { desk?.toasts ?? app.toasts }

    var body: some View {
        SettingsForm(title: tr("Connect with Claude", "Mit Claude verbinden")) {
            if sender.isConnected {
                Section {
                    SettingsLabel(title: tr("Connected", "Verbunden"), symbol: "checkmark.circle.fill", tint: Palette.better, note: tr("One tap in the list sends your notes", "Ein Tipp in der Liste sendet deine Notizen"))
                    Button(role: .destructive) { sender.disconnect() } label: { SettingsActionLabel(tr("Disconnect", "Verbindung trennen"), symbol: "xmark.circle", isDanger: true) }
                } footer: {
                    SettingsFooter(tr("The token stays valid until you delete it with the task in Claude.", "Der Token gilt weiter, bis du ihn bei der Aufgabe in Claude löschst."))
                }
            }
            Section {
                step(1, tr("Open your tasks in Claude and choose the one for the test notes.", "Öffne deine Aufgaben in Claude und wähle die für die Testnotizen."))
                Link(destination: Self.tasks) { SettingsActionLabel(tr("Open tasks", "Aufgaben öffnen"), symbol: "arrow.up.right.square") }
                step(2, tr("Menu next to the name, Edit. At Trigger tap + and choose API.", "Menü neben dem Namen, dann Edit. Bei Trigger auf + tippen und API wählen."))
                step(3, tr("Copy the Fire URL. Then Generate token and copy the token, it is shown only once.", "Kopiere die Fire URL. Dann Generate token, und kopiere den Token, er erscheint nur einmal."))
            }
            Section {
                TextField("Fire URL", text: $address, prompt: Text(verbatim: "https://api.anthropic.com/…/fire").foregroundStyle(Palette.axis))
                    .plainTyping()
                    .accessibilityIdentifier("testnotes.address")
                SecureField("Token", text: $token, prompt: Text(verbatim: "sk-ant-oat01-…").foregroundStyle(Palette.axis))
                    .plainTyping()
                    .accessibilityIdentifier("testnotes.token")
                Button(action: connect) { SettingsActionLabel(tr("Connect", "Verbinden"), symbol: "link") }
                    .disabled(address.isEmpty && token.isEmpty)
                    .accessibilityIdentifier("testnotes.save")
            } footer: {
                VStack(alignment: .leading, spacing: Space.small) {
                    if let problem { SettingsFooter(problem) }
                    SettingsFooter(tr("The token can only start this one task. It is kept in your iCloud Keychain, so your other devices are connected too.",
                                      "Der Token kann nur diese eine Aufgabe starten. Er liegt in deinem iCloud-Schlüsselbund, damit sind auch deine anderen Geräte verbunden."))
                    SettingsFooter(tr("What you send goes to Anthropic: the text of your notes, the page, the time, your device and the version of Hera. No pictures and no health values, unless you type them.",
                                      "Was du sendest, geht an Anthropic: der Text deiner Notizen, die Seite, die Zeit, dein Gerät und die Version von Hera. Keine Bilder und keine Gesundheitswerte, außer du schreibst sie hinein."))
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

    private func connect() {
        switch TestNoteLine.read(address + "\n" + token) {
        case .success(let line):
            guard sender.connect(line) else { problem = tr("The keychain refused it. Try again.", "Der Schlüsselbund hat ihn nicht angenommen. Versuch es noch einmal."); return }
            address = ""
            token = ""
            problem = nil
            toasts.show(tr("Connected", "Verbunden"), symbol: "checkmark.circle.fill")
            dismiss()
        case .failure(.noAddress): problem = tr("The Fire URL is missing. It ends with /fire.", "Es fehlt die Fire URL. Sie endet auf /fire.")
        case .failure(.noToken): problem = tr("The token is missing. It begins with sk-ant-oat01-.", "Es fehlt der Token. Er beginnt mit sk-ant-oat01-.")
        case .failure(.isAPIKey): problem = tr("That is an API key. The task needs its own token, it begins with sk-ant-oat01-.", "Das ist ein API-Schlüssel. Die Aufgabe braucht ihren eigenen Token, er beginnt mit sk-ant-oat01-.")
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
