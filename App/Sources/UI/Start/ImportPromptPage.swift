import SwiftUI
import BinisoftKit
import HeraCore

/// Four steps: copy a text, give it to any AI, bring the answer back, look at it and import.
struct ImportPromptPage: View {
    let kind: ImportPromptKind
    @Environment(AppModel.self) private var app
    @State private var reader = ImportReader()
    @State private var wish = ""
    @State private var chosen: Set<String> = []
    @FocusState private var isWriting: Bool

    var body: some View {
        HeraPage(spacing: Space.section) {
            header
            if case .plan = kind { wishCard }
            if case .plan = kind { factsRow }
            copyCard
            answerCard
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .navigationTitle(kind.title)
        .inlineNavigationTitle()
        .importFlow(reader)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: kind.symbol, tint: kind.tint, size: 44)
            StartText(kind.summary)
        }
    }

    // MARK: What it should be about

    private var wishCard: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What do you want?", "Was wünschst du dir?"), detail: tr("Optional, in your own words", "Freiwillig, in deinen Worten"))
            TextField(tr("Your wish", "Dein Wunsch"), text: $wish, prompt: Text(example).foregroundStyle(Palette.axis), axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(3...8)
                .focused($isWriting)
                .font(.body)
                .foregroundStyle(Palette.text)
                .padding(Space.large)
                .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
                .contentShape(.rect)
                .onTapGesture { isWriting = true }
        }
    }

    private var example: String {
        guard case .plan(let prompt) = kind else { return "" }
        return switch prompt {
        case .full: tr("For example: a calm month with walks, better sleep and less coffee", "Zum Beispiel: ein ruhiger Monat mit Spaziergängen, besserem Schlaf und weniger Kaffee")
        case .training: tr("For example: a 10K in 12 weeks, three days a week, no hills", "Zum Beispiel: 10 Kilometer in 12 Wochen, drei Tage pro Woche, ohne Berge")
        case .sleep: tr("For example: I lie awake for a long time and want a fixed evening routine", "Zum Beispiel: Ich liege lange wach und möchte einen festen Abendablauf")
        case .supplements: tr("For example: magnesium in the evening, vitamin D with breakfast", "Zum Beispiel: Magnesium am Abend, Vitamin D zum Frühstück")
        case .audio: tr("For example: ten minutes to wind down, calm voice, rain", "Zum Beispiel: zehn Minuten zum Runterkommen, ruhige Stimme, Regen")
        case .habits: tr("For example: drink more water and move a little after lunch", "Zum Beispiel: mehr Wasser trinken und nach dem Mittagessen kurz bewegen")
        }
    }

    private var facts: [PersonFact] {
        let store = app.store
        let goals: [String] = store.goals.filter { !$0.isFinished }.map { $0.content.title.isEmpty ? $0.content.metric.title : $0.content.title }
        let programs: [String] = store.programs.filter(\.isGoingOn).map(\.program.title)
        return PersonFact.known(profile: store.person.profile, series: app.health.series, goals: goals, programs: programs, today: DayKey(Date()))
    }

    /// A dozen switches would push the steps far down, so they have their own page.
    @ViewBuilder private var factsRow: some View {
        let known = facts
        if !known.isEmpty {
            HeraCard(padding: 0) {
                NavigationLink { ImportFactsPage(facts: known, chosen: $chosen) } label: {
                    StartRow(symbol: "person.crop.circle", tint: Palette.info, title: tr("What may the AI know about you?", "Was darf die KI über dich wissen?"),
                             detail: chosen.isEmpty ? tr("Nothing so far. Choose what helps it.", "Bisher nichts. Wähl aus, was ihr hilft.")
                                 : tr("\(chosen.count) of \(known.count) values go along", "\(chosen.count) von \(known.count) Angaben gehen mit"))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Space.large)
                .padding(.vertical, Space.small)
            }
        }
    }

    private var text: String {
        switch kind {
        case .plan(let prompt):
            let about = HeraPrompt.aboutMe(wish: wish, facts: facts.filter { chosen.contains($0.id) })
            return prompt.text(german: HeraLanguage.isGerman, facts: about, today: DayKey(Date()))
        case .labs: return LabCSV.prompt(library: app.store.labLibrary)
        }
    }

    // MARK: Out and back

    private var copyCard: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("This is how it works", "So geht es"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    StartStep(number: 1, title: tr("Copy the prompt", "Prompt kopieren"),
                              text: tr("It explains to the AI what Hera can read.", "Er erklärt der KI, was Hera lesen kann."))
                    StartStep(number: 2, title: tr("Paste it into your AI", "In deine KI einfügen"), text: second)
                    StartStep(number: 3, title: tr("Bring the answer back", "Antwort zurückholen"),
                              text: tr("Copy the whole answer, or save the file the AI gives you. Then come back to this page.", "Kopier die ganze Antwort oder sichere die Datei, die dir die KI gibt. Dann komm auf diese Seite zurück."))
                    StartStep(number: 4, title: tr("Look and import", "Ansehen und importieren"),
                              text: tr("Hera shows you first what would be added. It is saved only when you tap Import.", "Hera zeigt dir zuerst, was dazukommt. Gespeichert wird erst, wenn du auf „Importieren“ tippst."))
                    StartCopyButton(title: tr("Copy the prompt", "Prompt kopieren"), isProminent: true) { text }
                    HStack(spacing: Space.medium) {
                        ShareLink(item: text) { Label(tr("Share", "Teilen"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                        NavigationLink { ImportTextPage(title: tr("The prompt", "Der Prompt"), text: text) } label: {
                            Label(tr("Read it", "Ansehen"), systemImage: "eye").frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.hera).controlSize(.large)
                }
            }
            Text(tr("Hera sends nothing. What you paste into another AI is covered by the rules of that company.",
                    "Hera schickt nichts weg. Was du in eine andere KI einfügst, unterliegt den Regeln dieser Firma."))
                .font(.footnote).foregroundStyle(Palette.label).padding(.horizontal, 4)
        }
    }

    private var second: String {
        switch kind {
        case .plan: tr("ChatGPT, Claude, Gemini or another one. It may ask you a few questions first.", "ChatGPT, Claude, Gemini oder eine andere. Vielleicht stellt sie dir zuerst ein paar Fragen.")
        case .labs: tr("Attach your reports as PDF or photo. Cover your name and insurance number first.", "Häng deine Befunde als PDF oder Foto an. Deck vorher Namen und Versicherungsnummer ab.")
        }
    }

    private var answerCard: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Do you have the answer?", "Hast du die Antwort?"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    PasteButton(payloadType: String.self) { pieces in
                        Task { @MainActor in reader.read(pieces.joined(separator: "\n"), store: app.store) }
                    }
                    .buttonBorderShape(.hera)
                    .tint(Palette.accent)
                    // The system writes white on this button. The light accent of the dark mode would be too weak behind it.
                    .environment(\.colorScheme, .light)
                    .frame(minHeight: 44)
                    StartText(tr("Copy the whole answer in your AI, then tap here.", "Kopier in deiner KI die ganze Antwort und tipp dann hier."))
                    Hairline()
                    Button { reader.isChoosingFile = true } label: {
                        StartRow(symbol: "folder.fill", title: tr("Open the file", "Datei öffnen"), detail: tr("If the AI gave you a file", "Falls die KI dir eine Datei gegeben hat"))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// What the person wants to tell the other AI. Everything is off at first.
private struct ImportFactsPage: View {
    let facts: [PersonFact]
    @Binding var chosen: Set<String>

    var body: some View {
        HeraPage(spacing: Space.large) {
            StartText(tr("Only what you switch on goes into the prompt. You paste it into the other AI yourself, Hera sends nothing.",
                         "Nur was du einschaltest, kommt in den Prompt. Du fügst ihn selbst in die andere KI ein, Hera schickt nichts weg."))
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("About you", "Über dich"), detail: nil, actionTitle: chosen.isEmpty ? tr("All", "Alle") : tr("None", "Keine")) {
                    withAnimation(.snappy) { chosen = chosen.isEmpty ? Set(facts.map(\.id)) : [] }
                }
                StartList(items: facts, inset: Space.large) { fact in
                    Toggle(isOn: choice(fact.id)) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(fact.title).font(.subheadline).foregroundStyle(Palette.text)
                            Text(fact.value).font(.footnote).foregroundStyle(Palette.label)
                        }
                    }
                    .toggleStyle(.switch)
                    .tint(Palette.accent)
                    .padding(.vertical, Space.small)
                    .frame(minHeight: 48)
                }
            }
        }
        .navigationTitle(tr("What the AI may know", "Was die KI wissen darf"))
        .inlineNavigationTitle()
    }

    private func choice(_ id: String) -> Binding<Bool> {
        Binding { chosen.contains(id) } set: { isOn in if isOn { chosen.insert(id) } else { chosen.remove(id) } }
    }
}

/// A long text to read and select: the prompt, the example file, the answer of an AI.
struct ImportTextPage: View {
    let title: String
    let text: String

    var body: some View {
        HeraPage {
            StartCopyButton(title: tr("Copy", "Kopieren")) { text }
            HeraCard {
                Text(text).font(.footnote.monospaced()).foregroundStyle(Palette.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        .navigationTitle(title)
        .inlineNavigationTitle()
    }
}
