import SwiftUI
import BinisoftKit
import HeraCore

/// Everything the file holds, compared with what is already in Hera. The person decides what stays, then it is saved once.
struct ImportPreview: View {
    let result: ImportResult
    @Environment(AppModel.self) private var app
    @State private var review: ImportReview
    @State private var isSaving = false

    init(result: ImportResult) {
        self.result = result
        _review = State(initialValue: result.review)
    }

    var body: some View {
        HeraPage(spacing: Space.section) {
            ImportSummary(review: review, name: result.name)
            if review.isEmpty { ImportNothingFound(review: review, text: result.text) }
            ForEach(review.kinds) { kind in ImportKindSection(kind: kind, review: $review) }
            if review.needsLabCheck { labCheck }
            if !review.remarks.isEmpty { ImportRemarks(remarks: review.remarks) }
            if !review.problems.isEmpty { ImportProblems(problems: review.problems, repair: review.repairMessage) }
            source
        }
        .navigationTitle(tr("Preview", "Vorschau"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView().controlSize(.small)
                } else if !review.isEmpty {
                    Button(tr("Import", "Importieren"), action: save).disabled(review.chosenCount == 0)
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    /// Saved in one go, then the sheet closes and the message with Undo appears on the page behind it.
    private func save() {
        guard !isSaving, review.chosenCount > 0 else { return }
        isSaving = true
        Task {
            // Lets the button show that something happens: thousands of rows take a moment.
            try? await Task.sleep(for: .milliseconds(60))
            app.store.apply(review.chosenFile, strength: review.chosenStrength, labs: review.chosenLabs)
            isSaving = false
            app.sheet = nil
        }
    }

    private var labCheck: some View {
        HeraCard {
            NavigationLink { LabScanView(text: review.labText ?? result.text) } label: {
                StartRow(symbol: "checklist", tint: Palette.info, title: tr("Check the open lab values", "Offene Laborwerte prüfen"),
                         detail: tr("Opens them row by row under “Read a report”", "Öffnet sie Zeile für Zeile unter „Befund einlesen“"))
            }
            .buttonStyle(.plain)
        }
    }

    private var source: some View {
        HeraCard {
            NavigationLink { ImportTextPage(title: result.name ?? tr("Pasted text", "Eingefügter Text"), text: String(result.text.prefix(200_000))) } label: {
                StartRow(symbol: "text.alignleft", tint: Palette.label, title: tr("Show the text", "Text ansehen"))
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - At the top

private struct ImportSummary: View {
    let review: ImportReview
    let name: String?

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(spacing: Space.medium) {
                    BuddyFigure(mood: review.isEmpty ? .uncertain : .idle, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline).font(.headline).foregroundStyle(Palette.text).contentTransition(.numericText())
                        Text(name ?? tr("Pasted text", "Eingefügter Text")).font(.footnote).foregroundStyle(Palette.label).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                if !review.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.small) { pills }
                        VStack(alignment: .leading, spacing: Space.small) { pills }
                    }
                }
            }
        }
        .animation(.snappy, value: review.chosenCount)
    }

    private var headline: String {
        let count = review.chosenCount
        if review.isEmpty { return tr("I didn't find anything I can use", "Ich habe nichts gefunden, das ich nehmen kann") }
        if count == 0 {
            return review.count(.same) == review.items.count ? tr("You already have all of this", "Das ist alles schon da") : tr("Nothing chosen", "Nichts ausgewählt")
        }
        return count == 1 ? tr("1 entry will be imported", "1 Eintrag wird importiert") : tr("\(count) entries will be imported", "\(count) Einträge werden importiert")
    }

    @ViewBuilder private var pills: some View {
        ForEach([ImportReview.Change.new, .changed, .same], id: \.self) { change in
            let count = review.count(change)
            if count > 0 { Pill(text: "\(count) \(change.word)", symbol: change.symbol, tint: change.tint) }
        }
    }
}

extension ImportReview.Change {
    var word: String {
        switch self {
        case .new: tr("new", "neu")
        case .changed: tr("changed", "geändert")
        case .same: tr("already there", "schon da")
        }
    }

    var symbol: String {
        switch self {
        case .new: "plus"
        case .changed: "pencil"
        case .same: "checkmark"
        }
    }

    var tint: Color {
        switch self {
        case .new: Palette.better
        case .changed: Palette.info
        case .same: Palette.label
        }
    }
}

// MARK: - One kind

private struct ImportKindSection: View {
    let kind: ImportReview.Kind
    @Binding var review: ImportReview

    /// More rows than this move to a page of their own.
    private static let shown = 6

    var body: some View {
        let items = review.items(kind)
        return VStack(alignment: .leading, spacing: Space.medium) {
            title(items)
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(items.prefix(Self.shown)) { item in
                        if item.id != items.first?.id { Hairline().padding(.leading, 52) }
                        ImportItemRow(item: item) { review.choose(item.id, $0) }
                    }
                    if items.count > Self.shown {
                        Hairline().padding(.leading, 52)
                        NavigationLink { ImportKindPage(kind: kind, review: $review) } label: {
                            HStack {
                                Text(tr("Show all \(items.count)", "Alle \(items.count) ansehen")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.axis).accessibilityHidden(true)
                            }
                            .padding(.horizontal, Space.large)
                            .frame(minHeight: 48)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, Space.small)
            }
        }
    }

    private func title(_ items: [ImportReview.Item]) -> some View {
        let open = items.filter { $0.change != .same }
        let hasChoice = open.contains(where: \.isChosen)
        return SectionTitle(kind.title, detail: kind.explanation, actionTitle: open.count < 2 ? nil : hasChoice ? tr("None", "Keine") : tr("All", "Alle")) {
            withAnimation(.snappy) { review.chooseAll(kind, !hasChoice) }
        }
    }
}

/// Every row of one kind, for long tables such as a journal of years.
private struct ImportKindPage: View {
    let kind: ImportReview.Kind
    @Binding var review: ImportReview

    var body: some View {
        let items = review.items(kind)
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    ImportItemRow(item: item) { review.choose(item.id, $0) }
                    Hairline().padding(.leading, 52)
                }
            }
            .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
            .padding(.horizontal, Space.large)
            .padding(.bottom, Space.section)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(kind.title)
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                let hasChoice = items.contains(where: \.isChosen)
                Button(hasChoice ? tr("None", "Keine") : tr("All", "Alle")) { withAnimation(.snappy) { review.chooseAll(kind, !hasChoice) } }
            }
        }
    }
}

private extension ImportReview.Kind {
    /// What happens with it after the import.
    var explanation: String {
        switch self {
        case .program: tr("You find them under Fitness, Programs, and start them when you like.", "Du findest sie unter Fitness, Programme, und startest sie, wann du willst.")
        case .session: tr("Ready to play at any time, with voice and sound.", "Jederzeit abspielbar, mit Stimme und Klang.")
        case .goal: tr("They start today.", "Sie beginnen heute.")
        case .experiment: tr("You start them yourself under Journal.", "Du startest sie selbst im Journal.")
        case .factor: tr("Hera asks them in your journal.", "Hera fragt sie im Journal ab.")
        case .measurement: tr("One value per day and metric.", "Ein Wert pro Tag und Messwert.")
        case .journal: tr("Your answers and notes of past days.", "Deine Antworten und Notizen vergangener Tage.")
        case .lab: tr("They become reports under Biology.", "Daraus werden Befunde unter Biologie.")
        case .strength: tr("For muscle load and strength.", "Für Muskelbelastung und Kraft.")
        }
    }
}

/// Tick, name, what it is and whether it is new. The arrow opens the content.
struct ImportItemRow: View {
    let item: ImportReview.Item
    let choose: (Bool) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button { withAnimation(.snappy) { choose(!item.isChosen) } } label: { content }
                .buttonStyle(.plain)
                .disabled(item.change == .same)
                .accessibilityAddTraits(item.isChosen ? .isSelected : [])
            if item.hasPage {
                NavigationLink { ImportItemPage(item: item) } label: {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.axis)
                        .frame(width: 44).frame(minHeight: 52).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Look inside: \(item.title)", "Hineinsehen: \(item.title)"))
            }
        }
        .padding(.leading, Space.large)
        .padding(.trailing, item.hasPage ? 4 : Space.large)
        .sensoryFeedback(.selection, trigger: item.isChosen)
    }

    private var content: some View {
        HStack(spacing: Space.medium) {
            Image(systemName: item.change == .same ? "checkmark" : item.isChosen ? "checkmark.circle.fill" : "circle")
                .font(item.change == .same ? .footnote.weight(.semibold) : .title3)
                .foregroundStyle(item.change == .same ? Palette.label : item.isChosen ? Palette.accent : Palette.axis)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(item.change == .same ? Palette.label : Palette.text)
                if !item.detail.isEmpty { Text(item.detail).font(.footnote).foregroundStyle(Palette.label) }
                if item.isUncertain {
                    Label(tr("Please compare with the report", "Bitte mit dem Befund vergleichen"), systemImage: "eye").font(.caption).foregroundStyle(Palette.worse)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            if item.change != .new { Pill(text: item.change.word, tint: item.change.tint) }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 52)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
