import SwiftUI
import BinisoftKit
import HeraCore

/// Paste or type the text. Explanations around the table don't matter: Hera finds the table by itself.
struct ImportPastePage: View {
    @Environment(AppModel.self) private var app
    @State private var reader = ImportReader()
    @State private var text = ""
    @FocusState private var isWriting: Bool

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            StartText(tr("Paste the whole answer. It doesn't matter if there are sentences before and after the table.",
                         "Füg die ganze Antwort ein. Sätze vor und nach der Tabelle stören nicht."))
            editor
            HStack(spacing: Space.medium) {
                PasteButton(payloadType: String.self) { pieces in
                    Task { @MainActor in
                        text = pieces.joined(separator: "\n")
                        isWriting = false
                    }
                }
                .buttonBorderShape(.hera)
                .tint(Palette.accent)
                // The system writes white on this button. The light accent of the dark mode would be too weak behind it.
                .environment(\.colorScheme, .light)
                Spacer(minLength: 0)
                if !isEmpty {
                    Text(lineCount).font(.footnote).monospacedDigit().foregroundStyle(Palette.label)
                    Button(tr("Clear", "Leeren"), systemImage: "xmark.circle.fill") { withAnimation(.snappy) { text = "" } }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.label)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
            }
            .frame(minHeight: 44)
        }
        .padding(.horizontal, Space.page)
        .padding(.bottom, Space.large)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(tr("Paste text", "Text einfügen"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Read", "Einlesen")) {
                    isWriting = false
                    reader.read(text, store: app.store)
                }
                .disabled(isEmpty || reader.isReading)
            }
        }
        .importFlow(reader)
    }

    private var editor: some View {
        TextEditor(text: $text)
            .font(.callout.monospaced())
            .foregroundStyle(Palette.text)
            .scrollContentBackground(.hidden)
            .focused($isWriting)
            .autocorrectionDisabled()
            .padding(Space.medium)
            .frame(maxHeight: .infinity)
            .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(tr("Paste here", "Hier einfügen")).font(.callout.monospaced()).foregroundStyle(Palette.axis)
                        .padding(.horizontal, Space.large).padding(.vertical, Space.page)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(tr("Text to import", "Text zum Importieren"))
    }

    private var lineCount: String {
        let count = text.split(whereSeparator: \.isNewline).count
        return count == 1 ? tr("1 line", "1 Zeile") : tr("\(HeraFormat.number(Double(count))) lines", "\(HeraFormat.number(Double(count))) Zeilen")
    }
}
