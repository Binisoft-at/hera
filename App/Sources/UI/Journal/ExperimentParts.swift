import SwiftUI
import BinisoftKit
import HeraCore

/// What to do differently, with the limit when there is one.
struct ExperimentChangeSection: View {
    @Binding var draft: ExperimentDraft
    let factor: JournalFactor

    var body: some View {
        Section {
            ForEach(options, id: \.self) { option in row(option) }
            limit
        } header: {
            SettingsHeader(tr("What do you do on the days with the change?", "Was machst du an den Tagen mit der Änderung?"))
        }
        .listRowBackground(Palette.card)
        .sensoryFeedback(.selection, trigger: draft.change)
    }

    /// The chosen change keeps its limit in the list. A plan from a file can bring a kind that isn't suggested here.
    private var options: [ExperimentChange] {
        let known = draft.changes.map { $0.isSameKind(as: draft.change) ? draft.change : $0 }
        return known.contains(draft.change) ? known : known + [draft.change]
    }

    private func row(_ option: ExperimentChange) -> some View {
        let isChosen = option == draft.change
        return Button { withAnimation(.snappy) { draft.change = option } } label: {
            HStack(spacing: Space.medium) {
                Text(ExperimentText.goal(option.goal, factor)).font(.subheadline.weight(isChosen ? .semibold : .regular)).foregroundStyle(Palette.text)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(isChosen ? Palette.accent : Palette.label)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    @ViewBuilder private var limit: some View {
        if let value = draft.change.limit, let range = draft.limits {
            Stepper(value: Binding { min(max(value, range.lowerBound), range.upperBound) } set: { draft.change.limit = $0 }, in: range, step: draft.limitStep) {
                Text(tr("Limit: \(number(value))", "Grenze: \(number(value))")).monospacedDigit().foregroundStyle(Palette.text)
            }
        } else if case .notAfter(let time) = draft.change {
            DatePicker(selection: Binding { time.date(on: DayKey(Date())) } set: { draft.change = .notAfter(ClockTime($0)) }, displayedComponents: .hourAndMinute) {
                Text(tr("Not after", "Nicht nach")).foregroundStyle(Palette.text)
            }
            .environment(\.locale, HeraLanguage.locale)
        }
    }

    private func number(_ value: Double) -> String {
        guard case .amount(let unit, _, _, _, _) = factor.answer else { return HeraFormat.number(value) }
        return unit.text(value)
    }
}

/// All questions to choose from, with search. The daily ones come first.
struct ExperimentFactorPicker: View {
    let chosen: String?
    let choose: (JournalFactor) -> Void

    @Environment(AppModel.self) private var app
    @State private var search = ""

    var body: some View {
        List {
            section(tr("Your questions", "Deine Fragen"), found(app.store.activeFactors))
            section(tr("More questions", "Weitere Fragen"), found(others))
            section(JournalSlot.automatic.title, found(app.store.automaticFactors))
        }
        .settingsRoom()
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .overlay {
            if !search.isEmpty, found(app.store.activeFactors + others + app.store.automaticFactors).isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: tr("Nothing found", "Nichts gefunden"),
                          message: tr("Try another word.", "Versuch ein anderes Wort."))
            }
        }
        .searchable(text: $search, prompt: Text(tr("Search questions", "Fragen suchen")))
        .navigationTitle(tr("Choose", "Auswählen"))
        .inlineNavigationTitle()
    }

    private var others: [JournalFactor] {
        let known = Set((app.store.activeFactors + JournalCatalog.checkIn).map(\.id))
        return app.store.factors.all.filter { !$0.isAutomatic && !known.contains($0.id) && !$0.group.isHiddenByDefault && $0.id != JournalCatalog.sickID }
    }

    private func found(_ factors: [JournalFactor]) -> [JournalFactor] { JournalCatalog.search(search, in: factors) }

    @ViewBuilder private func section(_ title: String, _ factors: [JournalFactor]) -> some View {
        if !factors.isEmpty {
            Section(heading: title) {
                ForEach(factors) { factor in
                    Button { choose(factor) } label: {
                        HStack(spacing: Space.small) {
                            JournalSetupLabel(factor: factor)
                            if factor.id == chosen { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Palette.accent) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(factor.id == chosen ? .isSelected : [])
                }
            }
            .listRowBackground(Palette.card)
        }
    }
}

/// Every day of an experiment as a little square: as usual, kept, not kept, unanswered, or still ahead.
struct ExperimentDayGrid: View {
    let days: [ExperimentDay]

    private var today: DayKey { DayKey(Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(days) { day in square(day) }
            }
            .frame(maxWidth: 420)
            legend
        }
    }

    private func square(_ day: ExperimentDay) -> some View {
        let shape = RoundedRectangle(cornerRadius: Space.small, style: .continuous)
        return ZStack {
            switch day.state {
            case .usual: shape.fill(Palette.track)
            case .kept: shape.fill(Palette.info)
            case .broken, .unanswered: shape.strokeBorder(Palette.info, lineWidth: 1.5)
            case .ahead: shape.strokeBorder(day.isChanged ? Palette.info.opacity(0.7) : Palette.control, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
            symbol(day.state)
        }
        .frame(height: 32)
        .overlay { if day.day == today { shape.inset(by: -3).stroke(Palette.text, lineWidth: 1.5) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HeraFormat.day(day.day))
        .accessibilityValue(text(day))
    }

    @ViewBuilder private func symbol(_ state: ExperimentDay.State) -> some View {
        switch state {
        case .kept: Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(Palette.card)
        case .broken: Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(Palette.info)
        case .unanswered: Text(verbatim: "–").font(.caption.weight(.bold)).foregroundStyle(Palette.info)
        case .usual, .ahead: EmptyView()
        }
    }

    private func text(_ day: ExperimentDay) -> String {
        switch day.state {
        case .usual: tr("As usual", "Wie gewohnt")
        case .kept: tr("With the change, done", "Mit der Änderung, gemacht")
        case .broken: tr("With the change, not done", "Mit der Änderung, nicht gemacht")
        case .unanswered: tr("With the change, no answer", "Mit der Änderung, keine Antwort")
        case .ahead: day.isChanged ? tr("Still ahead, with the change", "Kommt noch, mit der Änderung") : tr("Still ahead, as usual", "Kommt noch, wie gewohnt")
        }
    }

    /// Only the signs that are there.
    private var legend: some View {
        let states = days.map(\.state)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), alignment: .leading)], alignment: .leading, spacing: 4) {
            if states.contains(.usual) { legendItem("square.fill", Palette.track, tr("As usual", "Wie gewohnt")) }
            if states.contains(.kept) { legendItem("checkmark.square.fill", Palette.info, tr("Done", "Gemacht")) }
            if states.contains(.broken) { legendItem("xmark.square", Palette.info, tr("Not done", "Nicht gemacht")) }
            if states.contains(.unanswered) { legendItem("minus.square", Palette.info, tr("No answer", "Keine Antwort")) }
            if states.contains(.ahead) { legendItem("square.dashed", Palette.label, tr("Still ahead", "Kommt noch")) }
        }
        .font(.caption)
        .foregroundStyle(Palette.label)
        .accessibilityHidden(true)
    }

    private func legendItem(_ symbol: String, _ tint: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text)
        }
    }
}

/// How far an experiment is, one part per phase: first as usual, then with the change. The words next to it say it for VoiceOver.
struct ExperimentPhaseBar: View {
    let experiment: JournalExperiment
    let day: DayKey

    private static let gap: CGFloat = 4

    var body: some View {
        let shares = experiment.phaseShares(on: day), total = CGFloat(max(1, shares.reduce(0) { $0 + $1.days }))
        GeometryReader { proxy in
            let room = max(0, proxy.size.width - Self.gap * CGFloat(max(0, shares.count - 1)))
            HStack(spacing: Self.gap) {
                ForEach(shares.indices, id: \.self) { index in
                    part(shares[index], width: room * CGFloat(shares[index].days) / total)
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    private func part(_ share: JournalExperiment.PhaseShare, width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Palette.track)
            if share.begun > 0 {
                Capsule()
                    .fill(share.isChanged ? Palette.info : Palette.label)
                    .frame(width: max(6, width * CGFloat(share.begun) / CGFloat(max(1, share.days))))
            }
        }
        .frame(width: width, height: 6)
    }
}

/// An idea for an experiment: what to do, what might change, and how long it takes.
struct ExperimentIdeaRow: View {
    let idea: ExperimentPlan

    @Environment(AppModel.self) private var app

    /// Nothing that is being tried right now.
    @MainActor static func open(_ app: AppModel) -> [ExperimentPlan] {
        let busy = Set(app.store.startedExperiments.filter { !$0.stored.isFinished }.map(\.factor.id))
        return ExperimentPlan.ideas(factors: app.store.factors, smokes: app.health.currentBioAge?.smokesNow == true).filter { !busy.contains($0.factor) }
    }

    var body: some View {
        let factor = app.store.factors[idea.factor]
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: factor?.symbol ?? "flask", tint: factor?.group.rowTint ?? Palette.label)
            VStack(alignment: .leading, spacing: 2) {
                Text(factor.map { ExperimentText.goal(idea.change.goal, $0) } ?? idea.question).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(tr("\(idea.outcome.title), 2 × \(idea.testDays) days", "\(idea.outcome.title), 2 × \(idea.testDays) Tage")).font(.caption).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
