import SwiftUI
import BinisoftKit
import HeraCore

/// Text from a patient portal, an e-mail or a table.
struct LabTextSheet: View {
    let read: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(tr("One value per line works best: name, value, unit, range.", "Am besten ein Wert pro Zeile: Name, Wert, Einheit, Bereich."))
                    .font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                LabTextBox(text: $text, example: tr("Calcium 2.40 mmol/l 2.20 - 2.55\nSodium 140 mmol/l 136 - 145", "Calcium 2,40 mmol/l 2,20 - 2,55\nNatrium 140 mmol/l 136 - 145"))
                LabPrivacyLine()
            }
            .padding(Space.large)
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle(tr("Paste text", "Text einfügen"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "Abbrechen")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Read", "Einlesen")) {
                        dismiss()
                        read(text)
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .sheetFrame(minWidth: 520, minHeight: 460)
    }
}

/// A field for a lot of text with a paste button.
private struct LabTextBox: View {
    @Binding var text: String
    let example: String

    var body: some View {
        VStack(alignment: .trailing, spacing: Space.small) {
            TextEditor(text: $text)
                .font(.callout.monospaced())
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .padding(Space.small)
                .frame(minHeight: 150, maxHeight: .infinity)
                .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(example).font(.callout.monospaced()).foregroundStyle(Palette.axis).padding(.horizontal, 13).padding(.vertical, 16).allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(tr("Text of the report", "Text des Befunds"))
            PasteButton(payloadType: String.self) { pieces in
                Task { @MainActor in text = pieces.joined(separator: "\n") }
            }
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
        }
    }
}

/// Another AI turns the report into a table that Hera can read. The person carries the text there and back.
struct LabPromptSheet: View {
    let prompt: String
    let read: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var answer = ""
    @State private var isCopied = false
    @State private var showsPrompt = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.large) {
                    step(1, tr("Copy the instruction", "Anleitung kopieren")) { copyPart }
                    step(2, tr("Give it to the AI with your report", "Gib sie der KI mit deinem Befund")) {
                        Text(tr("Your report leaves this device there. Cover your name and insurance number first.",
                                "Dort verlässt dein Befund dieses Gerät. Deck vorher deinen Namen und die Versicherungsnummer ab."))
                            .font(.subheadline).foregroundStyle(Palette.body)
                    }
                    step(3, tr("Paste the answer here", "Antwort hier einfügen")) {
                        LabTextBox(text: $answer, example: "date,marker,value,unit,…").frame(height: 260)
                    }
                    Text(tr("Got a file instead? Choose it on the page before.", "Hast du eine Datei bekommen? Wähl sie auf der Seite davor."))
                        .font(.footnote).foregroundStyle(Palette.label)
                }
                .padding(Space.large)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle(tr("With another AI", "Mit einer anderen KI"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "Abbrechen")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Read", "Einlesen")) {
                        dismiss()
                        read(answer)
                    }
                    .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .sheetFrame(minWidth: 560, minHeight: 640)
    }

    private var copyPart: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack(spacing: Space.small) {
                Button {
                    Clipboard.copy(prompt)
                    withAnimation(.snappy) { isCopied = true }
                } label: {
                    Label(isCopied ? tr("Copied", "Kopiert") : tr("Copy", "Kopieren"), systemImage: isCopied ? "checkmark" : "doc.on.doc")
                        .foregroundStyle(Palette.onAccent)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
                ShareLink(item: prompt) { Label(tr("Share", "Teilen"), systemImage: "square.and.arrow.up").frame(minHeight: 30) }.buttonStyle(.bordered)
            }
            .buttonBorderShape(.capsule)
            .sensoryFeedback(.success, trigger: isCopied)
            DisclosureGroup(tr("Show the instruction", "Anleitung zeigen"), isExpanded: $showsPrompt) {
                Text(prompt).font(.caption.monospaced()).foregroundStyle(Palette.body).textSelection(.enabled)
                    .padding(Space.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.raised, in: .rect(cornerRadius: 12, style: .continuous))
            }
            .font(.subheadline)
            .tint(Palette.accent)
        }
    }

    private func step<Content: View>(_ number: Int, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    Text(verbatim: "\(number)").font(.headline).foregroundStyle(Palette.card).frame(width: 28, height: 28).background(Palette.text, in: .circle)
                    Text(title).font(.headline).foregroundStyle(Palette.text)
                }
                .accessibilityElement(children: .combine)
                content()
            }
        }
    }
}
