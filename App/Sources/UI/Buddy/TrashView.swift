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
                    EmptyHint(symbol: "trash", title: tr("The trash is empty", "Der Papierkorb ist leer"),
                              message: tr("Deleted programs, goals, own questions, lab reports and measurements wait here for 30\u{00A0}days.",
                                          "Gelöschte Programme, Ziele, eigene Fragen, Laborbefunde und Messwerte warten hier 30\u{00A0}Tage lang."))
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
        .task { entries = app.store.trash() }
        .animation(.snappy, value: entries)
        .confirmationDialog(tr("Empty the trash?", "Papierkorb leeren?"), isPresented: $asksToEmpty, titleVisibility: .visible) {
            Button(tr("Delete for good", "Endgültig löschen"), role: .destructive) {
                app.store.deleteForGood(entries)
                entries = app.store.trash()
            }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(tr("This can't be undone. Programs, goals and questions disappear on all your devices.", "Das lässt sich nicht rückgängig machen. Programme, Ziele und Fragen verschwinden auf allen deinen Geräten."))
        }
    }

    private func row(_ entry: TrashEntry) -> some View {
        HStack(spacing: Space.small) {
            SettingsLabel(title: entry.title.isEmpty ? name(entry.kind) : entry.title, symbol: symbol(entry.kind), tint: Palette.label, note: note(entry))
            Spacer(minLength: 0)
            Button(tr("Restore", "Wiederherstellen"), systemImage: "arrow.uturn.backward") {
                app.store.restore(entry)
                entries = app.store.trash()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel(tr("Restore \(entry.title)", "\(entry.title) wiederherstellen"))
        }
        .swipeActions(edge: .trailing) {
            Button(tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) {
                app.store.deleteForGood([entry])
                entries = app.store.trash()
            }
        }
        .contextMenu {
            Button(tr("Delete for good", "Endgültig löschen"), systemImage: "trash", role: .destructive) {
                app.store.deleteForGood([entry])
                entries = app.store.trash()
            }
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
        }
    }
}
