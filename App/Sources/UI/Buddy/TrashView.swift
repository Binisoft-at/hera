import SwiftUI
import HeraCore

/// Settings → Trash: what was deleted in the last 30 days, with a way back.
struct TrashView: View {
    @Environment(AppModel.self) private var app
    @State private var entries: [TrashEntry] = []
    @State private var asksToEmpty = false

    var body: some View {
        SettingsForm(title: tr("Trash", "Papierkorb")) {
            if entries.isEmpty {
                Section {
                    EmptyHint(hera: .idle, symbol: "trash", title: tr("The trash is empty", "Der Papierkorb ist leer"),
                              message: tr("Deleted chats, programs, goals, own questions, lab reports and measurements wait here for 30\u{00A0}days.",
                                          "Gelöschte Chats, Programme, Ziele, eigene Fragen, Laborbefunde und Messwerte warten hier 30\u{00A0}Tage lang."))
                }
            } else {
                Section {
                    ForEach(entries) { entry in row(entry) }
                } footer: {
                    SettingsFooter(tr("After 30 days they are gone for good. Single journal answers aren't listed here, you can enter them again.",
                                      "Nach 30\u{00A0}Tagen sind sie endgültig weg. Einzelne Journal-Antworten stehen hier nicht, die kannst du neu eintragen."))
                }
                Section {
                    Button(tr("Empty the trash", "Papierkorb leeren"), role: .destructive) { asksToEmpty = true }.foregroundStyle(Palette.danger)
                }
            }
        }
        .task { await reload() }
        .animation(.snappy, value: entries)
        .confirmationDialog(tr("Empty the trash?", "Papierkorb leeren?"), isPresented: $asksToEmpty, titleVisibility: .visible) {
            Button(tr("Delete for good", "Endgültig löschen"), role: .destructive) {
                deleteForGood(entries)
            }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(tr("This can't be undone. Programs, goals and questions disappear on all your devices.", "Das lässt sich nicht rückgängig machen. Programme, Ziele und Fragen verschwinden auf allen deinen Geräten."))
        }
    }

    // MARK: Entries and chats

    private func reload() async {
        let policy = app.store.trashPolicy
        let chats = await app.buddy.shelf.deleted().map { chat in
            TrashEntry(id: chat.id, kind: .chat, title: chat.title, detail: "", deletedAt: chat.deletedAt, daysLeft: policy.daysLeft(deletedAt: chat.deletedAt))
        }
        entries = (app.store.trash() + chats).sorted { $0.deletedAt > $1.deletedAt }
    }

    private func restore(_ entry: TrashEntry) {
        app.store.restore(entry)
        Task {
            if entry.kind == .chat {
                await app.buddy.shelf.restore(entry.id)
                app.store.tell(tr("“\(entry.title)” is back", "„\(entry.title)“ ist wieder da"), symbol: "arrow.uturn.backward.circle.fill")
            }
            await reload()
        }
    }

    private func deleteForGood(_ gone: [TrashEntry]) {
        app.store.deleteForGood(gone)
        let chats = gone.filter { $0.kind == .chat }.map(\.id)
        Task {
            if !chats.isEmpty { await app.buddy.shelf.deleteForGood(chats) }
            await reload()
        }
    }

    private func row(_ entry: TrashEntry) -> some View {
        HStack(spacing: Space.small) {
            SettingsLabel(title: entry.title.isEmpty ? name(entry.kind) : entry.title, symbol: symbol(entry.kind), tint: Palette.label, note: note(entry))
            Spacer(minLength: 0)
            Button(tr("Restore", "Wiederherstellen"), systemImage: "arrow.uturn.backward") {
                restore(entry)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.hera)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel(tr("Restore \(entry.title)", "\(entry.title) wiederherstellen"))
        }
        .swipeActions(edge: .trailing) {
            Button(tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) { deleteForGood([entry]) }
        }
        .contextMenu {
            Button(tr("Delete for good", "Endgültig löschen"), systemImage: "trash", role: .destructive) { deleteForGood([entry]) }
        }
    }

    private func note(_ entry: TrashEntry) -> String {
        let left = switch entry.daysLeft {
        case 0: tr("last day", "letzter Tag")
        case 1: tr("1 more day", "noch 1 Tag")
        default: tr("\(entry.daysLeft) more days", "noch \(entry.daysLeft) Tage")
        }
        return [name(entry.kind), entry.detail, left].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func name(_ kind: TrashEntry.Kind) -> String {
        switch kind {
        case .program: tr("Program", "Programm")
        case .goal: tr("Goal", "Ziel")
        case .experiment: tr("Experiment", "Experiment")
        case .session: tr("Session", "Einheit")
        case .question: tr("Journal question", "Journal-Frage")
        case .report: tr("Lab report", "Laborbefund")
        case .measurement: tr("Measurement", "Messwert")
        case .chat: "Chat"
        }
    }

    private func symbol(_ kind: TrashEntry.Kind) -> String {
        switch kind {
        case .program: "flag"
        case .goal: "target"
        case .experiment: "flask"
        case .session: "figure.mind.and.body"
        case .question: "book"
        case .report: "testtube.2"
        case .measurement: "ruler"
        case .chat: "bubble.left.and.bubble.right"
        }
    }
}
