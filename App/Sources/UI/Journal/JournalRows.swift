import SwiftUI
import HeraCore

/// One question of the day with its control. The title opens the question's own page.
struct JournalQuestionRow: View {
    let row: JournalRow

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isStacked: Bool { typeSize.isAccessibilitySize || row.factor.needsOwnLine }

    var body: some View {
        layout {
            VStack(alignment: .leading, spacing: 0) {
                title
                if row.isCopied { confirm }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            JournalAnswerControl(row: row) { value in
                app.store.answer(row.factor, value, on: row.day)
            }
            // Under the words, not under the symbol.
            .padding(.leading, row.factor.needsOwnLine && !typeSize.isAccessibilitySize ? 38 : 0)
        }
        .frame(minHeight: 52)
        .contextMenu { JournalRowMenu(factor: row.factor) }
    }

    /// Side by side, or below each other when the text is very large or the control needs the room.
    private var layout: AnyLayout {
        isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Space.small))
    }

    private var title: some View {
        Button { app.open(.journalFactor(id: row.factor.id)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: row.factor.symbol, tint: row.factor.group.rowTint)
                VStack(alignment: .leading, spacing: 1) {
                    JournalRowTitle(factor: row.factor)
                    if let detail {
                        ShortText(detail).font(.caption).foregroundStyle(Palette.label)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Opens this question", "Öffnet diese Frage"))
    }

    private var detail: String? {
        row.sourceText ?? row.factor.note?.text
    }

    private var confirm: some View {
        Button { withAnimation(.snappy) { app.store.confirm([row]) } } label: {
            Label(tr("From yesterday. Is that right?", "Von gestern. Stimmt das?"), systemImage: "doc.on.doc")
                .font(.caption.weight(.medium))
                .foregroundStyle(Palette.info)
                .padding(.leading, 44)
                .frame(minHeight: 44, alignment: .top)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Confirms the answer", "Bestätigt die Antwort"))
    }
}

/// A row Hera fills in by herself: measured value, ring towards the goal, and a menu to correct it.
struct JournalMeasuredRow: View {
    let row: JournalRow

    /// Nothing is saved yet: the journal is in iCloud, and a value from Apple Health may not get there just by a tap on the menu.
    @State private var isTakingOver = false

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        layout {
            Button { app.open(.journalFactor(id: row.factor.id)) } label: { title }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
            if usesControl {
                JournalAnswerControl(row: row) { value in set(value) }
            } else {
                menu
            }
        }
        .frame(minHeight: 52)
    }

    private var layout: AnyLayout {
        typeSize.isAccessibilitySize || (usesControl && row.factor.needsOwnLine) ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: Space.small))
    }

    /// Amounts and times get their full control once the person has taken over.
    private var usesControl: Bool { (row.own != nil || isTakingOver) && !row.factor.answer.isYesNo }

    private func set(_ value: JournalValue?) {
        withAnimation(.snappy) {
            isTakingOver = false
            app.store.answer(row.factor, value, on: row.day)
        }
    }

    private var title: some View {
        HStack(spacing: Space.medium) {
            JournalRingBadge(symbol: row.factor.symbol, tint: row.factor.group.rowTint, progress: row.reading?.progress)
            VStack(alignment: .leading, spacing: 1) {
                JournalRowTitle(factor: row.factor)
                ShortText(detail).font(.caption).foregroundStyle(Palette.label).monospacedDigit()
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let measured = row.measuredText
        if row.origin == .person {
            guard let measured else { return tr("From you", "Von dir") }
            return tr("From you. Measured: \(measured)", "Von dir. Gemessen: \(measured)")
        }
        let isAhead = row.day >= JournalAutomatic.day(of: Date())
        if let measured = row.measuredText(isRunning: isAhead) { return measured }
        return isAhead && row.factor.timing == .night ? tr("Known tomorrow morning", "Kommt morgen früh") : tr("Not measured", "Nicht gemessen")
    }

    private var menu: some View {
        Menu {
            if row.factor.answer.isYesNo {
                Button(tr("Yes", "Ja"), systemImage: "checkmark") { set(.yes) }
                Button(tr("No", "Nein"), systemImage: "xmark") { set(.no) }
            } else {
                Button(tr("Enter it myself", "Selbst eintragen"), systemImage: "hand.tap") { withAnimation(.snappy) { isTakingOver = true } }
            }
            if row.own != nil {
                Button(tr("Use the measured value", "Messung verwenden"), systemImage: "wand.and.stars") { set(nil) }
            }
        } label: {
            Image(systemName: stateSymbol)
                .font(.title3)
                .foregroundStyle(row.value == nil ? Palette.label : Palette.text)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(row.factor.title.text)
        .accessibilityValue(row.factor.text(row.value))
        .accessibilityHint(tr("Lets you correct it", "Lässt dich korrigieren"))
    }

    private var stateSymbol: String {
        switch row.value {
        case .yes?: "checkmark.circle.fill"
        case .no?: "xmark.circle"
        case nil: "minus.circle"
        default: row.origin == .person ? "hand.tap.fill" : "checkmark.circle.fill"
        }
    }
}

/// The name of a question, with a small mark when Hera has a reliable finding about it. The row opens the question's page,
/// and there the finding comes first.
private struct JournalRowTitle: View {
    let factor: JournalFactor

    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(factor.title.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
            if app.health.insights?.findings(for: factor.id).isEmpty == false {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.caption)
                    .foregroundStyle(Palette.info)
                    .help(tr("Hera found a pattern", "Hera hat ein Muster gefunden"))
                    .accessibilityLabel(tr("Hera found a pattern", "Hera hat ein Muster gefunden"))
            }
        }
    }
}

/// The symbol in a circle, with a ring that fills towards the day's goal.
struct JournalRingBadge: View {
    let symbol: String
    let tint: Color
    /// 0…1. nil = nothing to fill.
    let progress: Double?

    var body: some View {
        ZStack {
            Circle().fill(tint.opacity(0.14))
            if let progress {
                Circle().inset(by: 1.25).stroke(Palette.track, lineWidth: 2.5)
                Circle().inset(by: 1.25).trim(from: 0, to: progress)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.snappy, value: progress)
            }
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(width: 34, height: 34)
        .accessibilityHidden(true)
    }
}

/// Long press on a question. Everything here can also be done on the question's page and in "Choose questions".
struct JournalRowMenu: View {
    let factor: JournalFactor
    var opensPage = true

    @Environment(AppModel.self) private var app

    var body: some View {
        let isFavourite = app.store.factorChoices[factor.id]?.isFavourite ?? false
        Button(isFavourite ? tr("Remove from favourites", "Aus Favoriten entfernen") : tr("Ask first", "Zuerst fragen"),
               systemImage: isFavourite ? "star.slash" : "star") { withAnimation(.snappy) { app.store.setFavourite(!isFavourite, factor: factor) } }
        if opensPage {
            Button(tr("Open question", "Frage öffnen"), systemImage: "info.circle") { app.open(.journalFactor(id: factor.id)) }
        }
        Button(tr("Don't ask any more", "Nicht mehr fragen"), systemImage: "eye.slash") { hide() }
    }

    private func hide() {
        let factor = self.factor, store = app.store
        withAnimation(.snappy) { store.setOn(false, factor: factor) }
        app.store.tell(tr("“\(factor.title.text)” is no longer asked", "„\(factor.title.text)“ wird nicht mehr gefragt"), symbol: "eye.slash") {
            store.setOn(true, factor: factor)
        }
    }
}
