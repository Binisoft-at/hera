import SwiftUI
import HeraCore

/// The body of the detail page about the Biological Age: how it moved, why, what would help, and how it is calculated.
struct BioAgePanel: View {
    @Environment(AppModel.self) private var app
    @State private var range = ChartRange.half

    /// One value a week, so shorter ranges would show a single dot.
    private static let ranges: [ChartRange] = [.quarter, .half, .year, .all]

    var body: some View {
        let result = app.health.bioAge.result(on: app.day)
        VStack(alignment: .leading, spacing: Space.section) {
            if app.health.phase == .starting {
                BioPlaceholder()
            } else if let result {
                if result.isUrgent {
                    UrgentPressureCard()
                } else if result.hasNumber {
                    number(result)
                } else {
                    BioMissingCard(result: result)
                }
            } else if app.health.isCalculating {
                HeraCard { CalculatingNote(progress: app.health.progress) }
            } else {
                HeraCard {
                    EmptyHint(symbol: "hourglass", title: tr("No number yet", "Noch keine Zahl"),
                              message: tr("Wear your watch for two weeks and answer a few questions.", "Trag deine Uhr zwei Wochen lang und beantworte ein paar Fragen."),
                              actionTitle: app.health.isMirror ? nil : tr("Answer questions", "Fragen beantworten"),
                              action: app.health.isMirror ? nil : { app.open(.questionnaire) }, hera: .uncertain)
                }
            }
            BioAgeMethod()
            MetricPatterns(metric: .biologicalAge)
            MetricGuideSections(metric: .biologicalAge)
        }
        .respectsReduceMotion()
    }

    @ViewBuilder private func number(_ result: BioAgeResult) -> some View {
        let before = app.health.bioAge.previous(to: result)
        VStack(alignment: .leading, spacing: Space.medium) {
            HeraCard {
                BioAgeHeadline(result: result, change: before.flatMap { result.change(since: $0) }, changeText: before.flatMap { result.changeText(since: $0) })
            }
            ConfidenceCard(result: result, labs: app.store.labHistory)
        }
        history(result)
        if let before { BioChangeSection(result: result, before: before) }
        BioLeverSection(result: result)
        BioReasonList(result: result)
        BioNoteSection(result: result)
    }

    // MARK: History

    private func history(_ result: BioAgeResult) -> some View {
        let data = ChartData.make(app.health.bioAge.series, metric: .biologicalAge, range: range, end: app.day)
        return VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("History", "Verlauf"), detail: tr("One number a week, every Monday", "Eine Zahl pro Woche, jeden Montag"))
            HeraCard(padding: 0) {
                VStack(alignment: .leading, spacing: Space.small) {
                    ChipRow(items: Self.ranges, selection: $range, title: { $0.title }).padding(.top, Space.small)
                    TrendChart(metric: .biologicalAge, data: data).padding(.horizontal, Space.large)
                    if data.points.count < 2 {
                        NoteLine(symbol: "calendar", text: tr("The line grows by one point every Monday.", "Die Linie wächst jeden Montag um einen Punkt."))
                            .padding(.horizontal, Space.large)
                    }
                    ForEach(updates(from: data.from, to: data.to)) { item in
                        NoteLine(symbol: "smallcircle.filled.circle", text: updateText(item), tint: Palette.info).padding(.horizontal, Space.large)
                    }
                }
                .padding(.bottom, Space.large)
            }
        }
    }

    /// Weeks whose number changed between two Mondays, because something new came in. The newest three are enough.
    private func updates(from first: DayKey, to last: DayKey) -> [BioAgeResult] {
        Array(app.health.bioAge.filter { !$0.updates.isEmpty && $0.week >= first && $0.week <= last }.suffix(3).reversed())
    }

    private func updateText(_ result: BioAgeResult) -> String {
        HeraFormat.day(result.computedOn) + ": " + result.updates.map(\.title).joined(separator: ", ")
    }
}

/// What moved the number since the last one, value by value.
struct BioChangeSection: View {
    let result: BioAgeResult
    let before: BioAgeResult

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let changes = result.changes(since: before)
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What changed", "Was sich geändert hat"), detail: result.changeText(since: before))
            HeraCard {
                if changes.isEmpty {
                    NoteLine(symbol: "equal.circle", text: tr("No value moved the number noticeably. That is normal for one week.",
                                                              "Kein Wert hat die Zahl spürbar bewegt. Das ist für eine Woche normal."))
                } else {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        ForEach(changes.prefix(6)) { change in
                            Button { app.open(change.row.place(in: result)) } label: { line(change) }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func line(_ change: BioChange) -> some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: change.row.item.id.symbol, tint: YearsText.color(change.years))
            VStack(alignment: .leading, spacing: 2) {
                Text(change.row.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(change.text(gramsPerDrink: app.store.person.gramsPerDrink)).font(.footnote).foregroundStyle(Palette.label)
                if typeSize.isAccessibilitySize { YearsText(years: change.years) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            if !typeSize.isAccessibilitySize { YearsText(years: change.years) }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The engine's own levers: realistic steps, each calculated through the whole model.
struct BioLeverSection: View {
    let result: BioAgeResult

    @Environment(AppModel.self) private var app
    @State private var levers: [BioImprovement] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            if !levers.isEmpty {
                SectionTitle(tr("What would help most", "Was am meisten helfen würde"),
                             detail: tr("A comparison between groups of people, not a promise.", "Ein Vergleich zwischen Gruppen von Menschen, kein Versprechen."))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        ForEach(levers) { lever in line(lever) }
                    }
                }
            }
        }
        .task(id: app.health.key(result)) { levers = BioAgeEngine.improvements(for: result) }
    }

    private func line(_ lever: BioImprovement) -> some View {
        Button { open(lever) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: lever.item.symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(lever.text(gramsPerDrink: app.store.person.gramsPerDrink)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(BioTexts.effect(lever)).font(.footnote).foregroundStyle(Palette.better)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.small)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func open(_ lever: BioImprovement) {
        guard let row = result.groups.flatMap({ result.rows(in: $0) }).first(where: { $0.item.id == lever.item }) else { return }
        app.open(row.place(in: result))
    }
}

/// Things worth knowing about this number: notes of the engine, and values that are shown but don't count.
struct BioNoteSection: View {
    let result: BioAgeResult

    var body: some View {
        if !result.notes.isEmpty || !result.shown.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Good to know", "Gut zu wissen"))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        ForEach(result.notes, id: \.self) { note in NoteLine(symbol: "info.circle", text: note.text) }
                        ForEach(result.shown) { value in shown(value) }
                    }
                }
            }
        }
    }

    private func shown(_ value: BioShownValue) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ValueRow(title: value.id.title, value: (value.id == .hrv ? MetricID.hrv : MetricID.diastolic).text(value.value))
            Text(value.id.reason).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
        }
    }
}
