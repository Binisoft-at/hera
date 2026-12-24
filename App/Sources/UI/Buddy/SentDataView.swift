import SwiftUI
import BinisoftKit
import HeraCore

/// "Was Claude bekommt": the same texts that go into a request, readable before a question is asked and after it was sent.
struct SentDataView: View {
    @Environment(AppModel.self) private var app
    @State private var question = ""
    @State private var report: SentReport?

    var body: some View {
        SettingsForm(title: tr("What Claude gets", "Was Claude bekommt")) {
            ask
            if let report { SentValuesSection(report: report) } else { nothingYet }
            sent
        }
        .task(id: question) {
            // The report picks the facts for the question again; not at every letter.
            if report != nil { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            report = app.buddy.report(question)
        }
    }

    private var ask: some View {
        Section {
            TextField(tr("Your question", "Deine Frage"), text: $question, prompt: Text(tr("Try a question", "Probier eine Frage aus")).foregroundStyle(Palette.axis), axis: .vertical)
                .labelsHidden()
                .foregroundStyle(Palette.text)
                .lineLimit(1...4)
        } footer: {
            SettingsFooter(tr("Typing here sends nothing. Below you see what this question would take along right now.",
                              "Hier wird nichts gesendet. Darunter siehst du, was diese Frage jetzt mitnehmen würde."))
        }
    }

    private var nothingYet: some View {
        Section {
            EmptyHint(symbol: "tray", title: tr("Nothing to send yet", "Noch nichts zu senden"),
                      message: tr("Hera has no numbers for today yet. A question would go out without any.", "Hera hat für heute noch keine Werte. Eine Frage ginge ohne Werte hinaus."))
        }
    }

    // MARK: What was sent

    private var sent: some View {
        Section {
            if let text = app.buddy.sentText, !text.isEmpty {
                DisclosureGroup(tr("Everything, word for word", "Alles, Wort für Wort")) {
                    Text(verbatim: text)
                        .font(.footnote.monospaced())
                        .foregroundStyle(Palette.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disclosureGroupStyle(QuietDisclosureStyle())
                CopyRow(text: text)
            } else {
                Text(tr("Nothing since Hera was opened.", "Nichts, seit Hera geöffnet wurde.")).foregroundStyle(Palette.label)
            }
        } header: {
            SettingsHeader(tr("Already sent", "Schon gesendet"))
        } footer: {
            SettingsFooter(tr("Hera's fixed instructions for Claude go along with every question. They include the names of your journal questions, so Claude can prepare an entry, but none of your answers.",
                              "Heras feste Anweisungen für Claude gehen bei jeder Frage mit. Darin stehen die Namen deiner Journal-Fragen, damit Claude einen Eintrag vorbereiten kann, aber keine deiner Antworten."))
        }
    }
}

/// What a question takes along right now: every value in its own row, and below what else goes with it.
struct SentValuesSection: View {
    var title: String?
    let report: SentReport

    var body: some View {
        Section {
            if report.items.isEmpty {
                Text(tr("No values.", "Keine Werte.")).foregroundStyle(Palette.label)
            }
            ForEach(report.items) { item in row(item) }
        } header: {
            SettingsHeader(title ?? count)
        } footer: {
            SettingsFooter(notes)
        }
    }

    private var count: String { report.items.isEmpty ? tr("Values", "Werte") : tr("\(report.items.count) values", "\(report.items.count) Werte") }

    private func row(_ item: SentReport.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Text(item.title).foregroundStyle(Palette.body)
            Spacer(minLength: Space.small)
            Text(item.value).foregroundStyle(Palette.text).multilineTextAlignment(.trailing).monospacedDigit()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    /// The sentences of the report without the values, which have their own rows.
    private var notes: String {
        let values = Set(report.items.map { "\($0.title): \($0.value)" } + [tr("No values.", "Keine Werte.")])
        return report.lines.filter { !values.contains($0) }.joined(separator: "\n")
    }
}

/// Copies a longer text and confirms it in place.
struct CopyRow: View {
    var title = tr("Copy", "Kopieren")
    let text: String
    @State private var isCopied = false

    var body: some View {
        Button {
            Clipboard.copy(text)
            isCopied = true
        } label: {
            SettingsActionLabel(isCopied ? tr("Copied", "Kopiert") : title, symbol: isCopied ? "checkmark" : "doc.on.doc")
                .contentTransition(.symbolEffect(.replace))
        }
        .sensoryFeedback(.success, trigger: isCopied) { _, new in new }
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: .seconds(1.6))
            isCopied = false
        }
    }
}
