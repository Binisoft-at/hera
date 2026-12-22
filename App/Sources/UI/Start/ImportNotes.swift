import SwiftUI
import BinisoftKit
import HeraCore

// What the preview says besides the entries: nothing found, left out, or not quite right in the file.

/// Nothing usable was found. Says why and what to do now.
struct ImportNothingFound: View {
    let review: ImportReview
    let text: String

    var body: some View {
        if review.looksLikeReport {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    StartText(tr("This looks like the text of a lab report. Hera can read it value by value.", "Das sieht nach dem Text eines Laborbefunds aus. Hera kann ihn Wert für Wert lesen."))
                    NavigationLink { LabScanView(text: text) } label: {
                        Label(tr("Read it as a report", "Als Befund einlesen"), systemImage: "testtube.2").foregroundStyle(Palette.onAccent).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).tint(Palette.accent)
                }
            }
        } else {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    Text(tr("Try this", "Das hilft meistens")).font(.headline).foregroundStyle(Palette.text)
                    StartStep(number: 1, title: tr("Take the whole answer", "Nimm die ganze Antwort"),
                              text: tr("The table begins with “# Hera file v1” or with a row of column names.", "Die Tabelle beginnt mit „# Hera file v1“ oder mit einer Zeile aus Spaltennamen."))
                    StartStep(number: 2, title: tr("Ask the AI for a CSV", "Bitte die KI um eine CSV"),
                              text: tr("Tables with lines and colours lose their columns when you copy them.", "Tabellen mit Linien und Farben verlieren beim Kopieren ihre Spalten."))
                    StartStep(number: 3, title: tr("Use a prompt from Hera", "Nimm einen Prompt von Hera"),
                              text: tr("Then the other AI knows what Hera can read.", "Dann weiß die andere KI, was Hera lesen kann."))
                }
            }
        }
    }
}

/// Things that are left out on purpose.
struct ImportRemarks: View {
    let remarks: [String]
    @State private var showsAll = false
    private static let shown = 4

    var body: some View {
        let visible = showsAll ? remarks : Array(remarks.prefix(Self.shown))
        return VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Good to know", "Gut zu wissen"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ForEach(Array(visible.enumerated()), id: \.offset) { _, remark in
                        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                            Image(systemName: "info.circle").foregroundStyle(Palette.info).accessibilityHidden(true)
                            StartText(remark)
                        }
                    }
                    if remarks.count > Self.shown { ImportMoreButton(count: remarks.count, showsAll: $showsAll) }
                }
            }
        }
    }
}

/// What the reader noticed in the file: line, what is wrong, and how to fix it.
struct ImportProblems: View {
    let problems: [FileProblem]
    let repair: String?
    @State private var showsAll = false
    private static let shown = 4

    private var sorted: [FileProblem] { problems.sorted { $0.severity > $1.severity } }

    private var title: String {
        problems.contains { $0.severity == .error } ? tr("Not everything could be read", "Nicht alles ließ sich lesen") : tr("Remarks about the file", "Hinweise zur Datei")
    }

    var body: some View {
        let all = sorted, visible = showsAll ? all : Array(all.prefix(Self.shown))
        return VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(title)
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ForEach(visible) { problem in
                        if problem.id != all.first?.id { Hairline() }
                        ImportProblemRow(problem: problem)
                    }
                    if all.count > Self.shown { ImportMoreButton(count: all.count, showsAll: $showsAll) }
                }
            }
            if let repair { repairCard(repair) }
        }
    }

    private func repairCard(_ text: String) -> some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(tr("Let the AI fix it", "Lass die KI das ausbessern")).font(.headline).foregroundStyle(Palette.text)
                StartText(tr("Copy this text into the same chat. It names every line and what Hera expects. Then paste the new answer here.",
                             "Kopier diesen Text in denselben Chat. Er nennt jede Zeile und was Hera erwartet. Füg danach die neue Antwort hier ein."))
                StartCopyButton(title: tr("Copy the correction prompt", "Korrektur-Prompt kopieren")) { text }
                NavigationLink { ImportTextPage(title: tr("Correction prompt", "Korrektur-Prompt"), text: text) } label: {
                    Text(tr("Read it first", "Vorher ansehen")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct ImportProblemRow: View {
    let problem: FileProblem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityLabel(word)
            VStack(alignment: .leading, spacing: 3) {
                if !problem.place.isEmpty { Text(problem.place).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.label) }
                Text(problem.text).font(.subheadline).foregroundStyle(Palette.text)
                if !problem.fix.isEmpty { Text(problem.fix).font(.footnote).foregroundStyle(Palette.body) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch problem.severity {
        case .info: "info.circle"
        case .warning: "pencil.circle"
        case .error: "minus.circle"
        }
    }

    private var tint: Color {
        switch problem.severity {
        case .info: Palette.info
        case .warning, .error: Palette.worse
        }
    }

    private var word: String {
        switch problem.severity {
        case .info: tr("Remark", "Hinweis")
        case .warning: tr("Changed or partly left out", "Geändert oder teilweise weggelassen")
        case .error: tr("Left out", "Weggelassen")
        }
    }
}

private struct ImportMoreButton: View {
    let count: Int
    @Binding var showsAll: Bool

    var body: some View {
        Button(showsAll ? tr("Show less", "Weniger zeigen") : tr("Show all \(count)", "Alle \(count) zeigen")) { withAnimation(.snappy) { showsAll.toggle() } }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.plain)
            .foregroundStyle(Palette.accent)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
    }
}
