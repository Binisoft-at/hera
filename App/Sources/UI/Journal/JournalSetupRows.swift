import SwiftUI
import HeraCore

/// A question in the list of choices: switch it on, star it, or open its page.
struct JournalSetupRow: View {
    let factor: JournalFactor
    let isOn: Bool
    /// While sorting only the handle matters.
    var isSorting = false
    let open: () -> Void

    @Environment(AppModel.self) private var app

    private var isFavourite: Bool { app.store.factorChoices[factor.id]?.isFavourite ?? false }

    var body: some View {
        HStack(spacing: Space.small) {
            Button(action: open) { JournalSetupLabel(factor: factor) }
                .buttonStyle(.plain)
                .accessibilityHint(tr("Opens this question", "Öffnet diese Frage"))
            if !isSorting {
                if isOn { star }
                Toggle(factor.title.text, isOn: Binding { isOn } set: { new in withAnimation(.snappy) { app.store.setOn(new, factor: factor) } })
                    .labelsHidden()
                    .tint(Palette.accent)
            }
        }
        .sensoryFeedback(.selection, trigger: isOn)
        .sensoryFeedback(.selection, trigger: isFavourite)
    }

    private var star: some View {
        Button { withAnimation(.snappy) { app.store.setFavourite(!isFavourite, factor: factor) } } label: {
            Image(systemName: isFavourite ? "star.fill" : "star")
                .foregroundStyle(isFavourite ? Palette.accent : Palette.label)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Favourite: \(factor.title.text)", "Favorit: \(factor.title.text)"))
        .accessibilityAddTraits(isFavourite ? .isSelected : [])
    }
}

/// A row that only opens the question's page.
struct JournalSetupLink: View {
    let factor: JournalFactor
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.small) {
                JournalSetupLabel(factor: factor)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Symbol, title and what kind of answer it takes.
struct JournalSetupLabel: View {
    let factor: JournalFactor

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: factor.symbol, tint: factor.group.rowTint)
            VStack(alignment: .leading, spacing: 1) {
                Text(factor.title.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(detail).font(.caption).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private var detail: String {
        if let note = factor.note?.text, !note.isEmpty { return note }
        let kind = FactorDraft.Kind(factor.answer).title
        return factor.isAutomatic ? kind : kind + " · " + factor.slot.title
    }
}

/// A group of questions that opens on demand, so sixty questions stay calm.
struct JournalSetupGroup: View {
    let group: JournalGroup
    let factors: [JournalFactor]
    let open: (JournalFactor) -> Void

    @Environment(AppModel.self) private var app

    var body: some View {
        DisclosureGroup {
            ForEach(factors) { factor in JournalSetupRow(factor: factor, isOn: app.store.isOn(factor)) { open(factor) } }
        } label: {
            JournalSetupGroupLabel(symbol: group.symbol, tint: group.rowTint, title: group.title, detail: count)
        }
    }

    private var count: String {
        let on = factors.count { app.store.isOn($0) }
        return on == 0 ? "\(factors.count)" : tr("\(on) of \(factors.count)", "\(on) von \(factors.count)")
    }
}

struct JournalSetupGroupLabel: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: tint)
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
            Spacer(minLength: Space.small)
            Text(detail).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
        }
        .frame(minHeight: 44)
    }
}
